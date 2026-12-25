import AppKit
import MudAppCore
import MudCore
import MudOutputView_macOS
import MudUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    /// The session and the models built around it (MudAppCore, I0b).
    let appSession: AppSession
    let session: SessionController
    let worlds: WorldsModel
    let scripts: ScriptsModel
    let plugins: PluginsModel
    let layout: LayoutStore
    let chat: ChatModel
    let map: MapPanelModel
    let asciiMap: MapModel
    let snd: SnDPanelModel
    let consider: ConsiderPanelModel
    /// In-game Help panel: receives captured help articles + drives navigation.
    let help: HelpPanelModel
    let market: MarketPanelModel
    /// Native leveldb reporting panel (read-only over the plugin's DB).
    let levels: LevelDBPanelModel
    /// Import/reset hooks for the plugin-owned DBs (dinv, leveldb).
    let pluginDBs: PluginDatabasesModel
    /// Auto-updater — we push the live "safe to interrupt" state to it so a
    /// background update check never pops mid-combat (#42, Phase 2b).
    let updater: Updater
    @Environment(\.openWindow) var openWindow
    @Environment(\.dismissWindow) var dismissWindow
    /// The session wiring's state (MudAppCore, I0b): connection state, the
    /// resume banner, the live GMCP snapshot, the completion sources, and the
    /// notification/cue/speech services. Owned here as `@State`, as its
    /// pieces were before; ``SessionWiring`` keeps it current.
    @State var live = SessionLiveState()
    /// Latest render-frame stats, held by reference (no re-render per flush);
    /// feeds the 10-minute render-health transcript note (#65 follow-up).
    @State var renderStats = RenderStatsBox()
    /// The shared performance instruments (MudAppCore; I3, #97).
    @State var diagnostics = PerformanceDiagnostics()
    /// Drives the "Save Layout…" name prompt.
    @State var showingSavePreset = false
    @State var newPresetName = ""
    /// Output font size (Appearance preference). Changing it recreates the
    /// output view, which re-renders the scrollback at the new size. Internal
    /// (not private) so `reportOutputGeometry` can read it + the font name for
    /// the NAWS character grid.
    @AppStorage("outputFontSize") var outputFontSize = 13.0
    /// Output font family ("" = system monospaced). Recreates the output view.
    @AppStorage("outputFontName") var outputFontName = "JetBrains Mono NL"
    @AppStorage(PerformanceDiagnosticsDefaults.key)
    var performanceDiagnosticsMode = PerformanceDiagnosticsDefaults.defaultMode
    /// Spell-check squiggles in the command input (General preference). Visual
    /// only; auto-correct/smart-quotes stay off regardless (they'd mangle
    /// commands). Default off — a command line squiggles a lot of game words.
    @AppStorage("commandSpellCheck") private var commandSpellCheck = false
    @AppStorage("inputGhostHint") private var inputGhostHint = true
    /// Opt-in: pressing Enter on an empty line resends the last command
    /// (MUSHclient's `auto_repeat`). Off by default — a bare Enter is normally
    /// an Aardwolf prompt-nudge.
    @AppStorage("autoRepeatCommand") private var autoRepeatCommand = false
    /// Selected colour theme (Appearance preference). Drives the output palette
    /// and the app-wide light/dark chrome appearance.
    @AppStorage("themeID") private var themeID = Theme.default.id
    @AppStorage("themeRevision") private var themeRevision = 0
    /// Keyboard "Navigation mode" (⌥⌘N, View menu). While on, bare-key macros
    /// fire on an empty input line; keypad/chord macros fire regardless. Shared
    /// with the menu toggle via the same UserDefaults key.
    @AppStorage("navigationMode") private var navigationMode = false

    // Status bar (bottom vitals bars) — per-bar visibility + number overlay mode.
    @AppStorage("statusBar.health") private var statusBarHealth = true
    @AppStorage("statusBar.mana") private var statusBarMana = true
    @AppStorage("statusBar.moves") private var statusBarMoves = true
    @AppStorage("statusBar.tnl") private var statusBarTNL = true
    @AppStorage("statusBar.enemy") private var statusBarEnemy = true
    @AppStorage("statusBar.align") private var statusBarAlign = true
    @AppStorage("statusBar.numberMode") private var statusBarNumberMode = StatusBarNumberMode.none.rawValue
    @AppStorage("statusBar.ticks") private var statusBarTicks = true
    // Per-bar colours (user-pickable). Defaults mirror StatusBarColors().
    @AppStorage("statusBar.color.health") private var statusColorHealth = "#00C000"
    @AppStorage("statusBar.color.mana") private var statusColorMana = "#2E6FFF"
    @AppStorage("statusBar.color.moves") private var statusColorMoves = "#FFFF00"
    @AppStorage("statusBar.color.tnl") private var statusColorTNL = "#CCCCCC"
    @AppStorage("statusBar.color.enemy") private var statusColorEnemy = "#FF3333"

    private var theme: Theme {
        _ = themeRevision
        return Theme.with(id: themeID)
    }

    /// Assemble the persisted per-bar toggles + number mode into the value the
    /// gauge bar renders from.
    private var statusBarConfig: StatusBarConfig {
        StatusBarConfig(
            showHealth: statusBarHealth,
            showMana: statusBarMana,
            showMoves: statusBarMoves,
            showTNL: statusBarTNL,
            showEnemy: statusBarEnemy,
            showAlign: statusBarAlign,
            numberMode: StatusBarNumberMode(rawValue: statusBarNumberMode) ?? .none,
            showTicks: statusBarTicks,
            colors: StatusBarColors(
                health: statusColorHealth,
                mana: statusColorMana,
                moves: statusColorMoves,
                tnl: statusColorTNL,
                enemy: statusColorEnemy
            )
        )
    }

    /// UserDefaults flag marking that the app has completed first-run
    /// setup (so we only auto-open the Worlds window once, ever).
    static let hasLaunchedKey = "com.proteles.hasLaunchedBefore"

    var body: some View {
        VStack(spacing: 0) {
            PanelLayoutView(store: layout, onDetach: detach) { kind in panelContent(kind) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Full-client-width vitals bars, below the whole dock (pushes the
            // panes up), so all six bars get the window's full horizontal extent.
            if !statusBarConfig.isEmpty {
                GaugeBarView(state: connectionState, gmcp: gmcp, config: statusBarConfig)
            }
        }
        .frame(minWidth: 820, minHeight: 460)
        .accessibilityIdentifier("main-content")
        .overlay(alignment: .top) { resumeBannerView }
        .animation(.easeInOut(duration: 0.2), value: resumeBanner)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { panelsMenu }
        }
        .onAppear { syncPerformanceDiagnosticsMode(performanceDiagnosticsMode) }
        .onChange(of: performanceDiagnosticsMode) { _, _ in
            syncPerformanceDiagnosticsMode(performanceDiagnosticsMode)
        }
        // The session wiring (MudAppCore, I0b): connection state + resume, the
        // GMCP model, the completion word source, the session preferences,
        // notifications, cues, speech, button-bar commands, and #87's offer.
        .sessionWiring(
            appSession,
            live: live,
            // Feed the mid-combat guard for background update checks (#42).
            onGMCPState: { updater.safeToInterrupt = $0.status?.isSafeToInterrupt ?? true },
            // Point the Levels panel at this character's leveldb.db (#44).
            onCharacter: { levels.character = $0 }
        )
        // Main-thread stall monitor (perf diagnostics) — logs UI-thread hitches
        // to the session transcript. Body lives in the extension (type budget).
        .task { await monitorMainThreadStalls() }
        // Thresholded performance attribution for #75. This is intentionally
        // separate from the watchdog so measured phases never write transcript
        // lines from inside the measured path.
        .task { await performanceProbeLoop() }
        // Periodic render-health note: proves in the transcript whether the
        // rendered document stays capped over a long session (#65 follow-up).
        .task { await renderHealthLoop() }
        // Report the configured output font to scripts (GetAlphaOption("output_font_name")).
        .task(id: outputFontName) {
            await session.setOutputFontName(outputFontName)
        }
        .task(id: worlds.activeProfileID) {
            await observeModuleListings(profileID: worlds.activeProfileID)
        }
        .task(id: plugins.moduleEnabled(SessionController.helpModuleID)) {
            applyHelpModulePresentation()
        }
        .task(id: plugins.moduleEnabled(SessionController.marketplaceModuleID)) {
            applyMarketplaceModulePresentation()
        }
        .task { await consumeHelpArticles() }
        .task { await consumeMarketCaptures() }
        .task {
            // Plugin OpenBrowser(url): confirm per plugin (remembering "Always"),
            // then open in the user's browser. The shim already vetted the scheme.
            for await request in session.openBrowserRequests {
                Self.handleOpenBrowser(request)
            }
        }
        .task(id: themeID) {
            // Flip the whole app's chrome (panels, materials, gauges) to
            // match the theme's light/dark appearance.
            NSApp.appearance = NSAppearance(named: theme.appearance == .light ? .aqua : .darkAqua)
        }
        .task {
            // Feed Search-and-Destroy's published window model to the panel.
            for await json in session.publishedModels {
                snd.update(json: json)
            }
        }
        .task {
            // Feed the native Consider feature's room-mob snapshots to its panel.
            for await snapshot in session.publishedConsider {
                consider.update(snapshot)
            }
        }
        .alert("Save Layout Preset", isPresented: $showingSavePreset) {
            TextField("Preset name", text: $newPresetName)
            Button("Save") { layout.savePreset(named: newPresetName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save the current panel arrangement so you can re-apply it later.")
        }
        // One-time mapper-migration prompt (D-111).
        .mapMigrationPrompt(session: session)
        .onAppear {
            wireSearchAndDestroy()
            // Bind the mapper at the app root so it's live regardless of which
            // dock tab is shown (e.g. for a menu-triggered map import).
            map.start()
            // Re-open windows for panels that were detached last session.
            for kind in layout.detached {
                openWindow(value: kind)
            }
        }
        .task { await launch() }
    }

    // `detach(_:)` + `panelContent(_:)` live in the extension below (keeps the
    // view body within the type-length budget).
}

extension ContentView {
    /// The main game column: MUD output + command input. (The graphical vitals
    /// bar lives at the window level so it spans the full client width — see
    /// ``body``.)
    private var gameColumn: some View {
        VStack(spacing: 0) {
            MudOutputView(
                store: session.scrollbackStore,
                palette: theme.palette,
                fontSize: CGFloat(outputFontSize),
                fontName: outputFontName,
                findable: true, // ⌘F find-in-scrollback (D-104)
                onCommand: { command in Task { try? await session.send(command) } },
                onFrameFlush: { stats in logSlowFrame(stats) },
                onHealthSnapshot: fullAttributionTextHealthRecorder
            )
            // Recreate (and re-render) when the theme or output font changes.
            .id("\(themeID)|\(themeRevision)|\(outputFontName)|\(outputFontSize)")
            // Backs Edit ▸ Find/Find Next/Find Previous (⌘F/⌘G/⇧⌘G, D-104):
            // route the action to this window's findable output view.
            .focusedSceneValue(\.outputFindAction) { action in
                MudOutputFindBar.perform(action, in: NSApp.keyWindow)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Report the live output-view size for plugins' GetInfo(280/281) (#30).
            .background(GeometryReader { proxy in
                Color.clear.task(id: proxy.size) { await reportOutputGeometry(proxy.size) }
            })
            // MUSHclient miniwindows drawn by shim plugins, composited over the
            // output (the miniwindow spike). Self-contained; layered under the
            // native floating panels so a docked Proteles panel stays foreground.
            .overlay { MiniWindowOverlay(session: session) }
            // Floating miniwindows (e.g. the Text Map) anchor to the top-right of
            // the game output, layered over it — not over the side dock.
            .overlay(alignment: .topTrailing) {
                FloatingPanelLayer(store: layout) { kind in panelContent(kind) }
            }
            LoginQuestionView(
                live: live,
                palette: theme.palette,
                font: MudOutputView.font(name: outputFontName, size: CGFloat(outputFontSize))
            )
            CommandInputView(
                onSubmit: { command in Task { try? await session.send(command) } },
                onSubmitBatch: sendBatch,
                onMacroKey: { chord, inputIsEmpty in
                    // Layer precedence + transcript diagnostics live in
                    // MacroKeyDispatch (D-102: macro → keypad → button hotkey).
                    MacroKeyDispatch.handle(
                        chord,
                        context: MacroContext(
                            inputIsEmpty: inputIsEmpty,
                            navigationModeOn: navigationMode
                        ),
                        scripts: scripts,
                        session: session
                    )
                },
                vocabulary: { makeCompletionVocabulary() },
                spellChecking: commandSpellCheck,
                ghostHint: inputGhostHint,
                autoRepeatLastCommand: autoRepeatCommand,
                commandInputEdits: session.commandInputEdits
            )
            .overlay(alignment: .trailing) {
                if navigationMode {
                    Text("NAV")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                        .padding(.trailing, 12)
                        .help("Navigation mode: bare keys send movement while the input line is empty.")
                }
            }
        }
    }

    /// Wire the S&D panel's actions to the live session: toolbar/row commands
    /// run through S&D's aliases, and the gear's "Import SnDdb.db…" opens a
    /// file picker and merges the chosen database into this world's store.
    private func wireSearchAndDestroy() {
        snd.onCommand = { command in
            Task { try? await session.send(command) }
        }
        consider.onCommand = { command in
            Task { try? await session.send(command) }
        }
        snd.onImport = { importSearchAndDestroyDatabase() }
        snd.onScan = { Task { await session.scanSearchAndDestroy() } }
        snd.onReset = { resetSearchAndDestroyDatabase() }
        snd.onInstall = { installSearchAndDestroy() }
        snd.isInstalled = scripts.isSearchAndDestroyInstalled
        loadAreaCompletions() // #32 A: cache S&D area keys for runto/xrt
        pluginDBs.onImportDinv = { importPluginDatabase(.dinv) }
        pluginDBs.onResetDinv = { resetPluginDatabase(.dinv) }
        pluginDBs.onImportLevelDB = { importPluginDatabase(.levelDB) }
        pluginDBs.onResetLevelDB = { resetPluginDatabase(.levelDB) }
    }

    /// Download + install the Search-and-Destroy plugin on request (S&D isn't
    /// bundled), then attach it live and update the panel's installed state.
    private func installSearchAndDestroy() {
        snd.installError = nil
        snd.isInstalling = true
        Task {
            do {
                try await scripts.installSearchAndDestroy()
                snd.isInstalled = scripts.isSearchAndDestroyInstalled
                await session.echoSystemNote(
                    "[S&D] Installed. Start a campaign or quest to see targets here."
                )
            } catch {
                snd.installError = error.localizedDescription
            }
            snd.isInstalling = false
        }
    }

    /// Empty the active world's `SnDdb.db` (development/testing): confirm, then
    /// delete all areas/mobs/keywords/history so importing can be re-tested.
    private func resetSearchAndDestroyDatabase() {
        guard worlds.activeProfileID != nil else {
            Task { await session.echoSystemNote("[S&D] Connect to a world first, then reset.") }
            return
        }
        let alert = NSAlert()
        alert.messageText = "Empty the Search & Destroy database?"
        alert.informativeText = "This permanently deletes all areas, mobs, keyword exceptions, and "
            + "history for this world. For development and testing."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Empty Database")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do {
                let url = try SearchAndDestroyStore.defaultStoreURL()
                try SearchAndDestroyStore(url: url).empty()
                await session.echoSystemNote("[S&D] Database reset to empty (testing).")
            } catch {
                await session.echoSystemNote("[S&D] Reset failed.")
            }
        }
    }

    /// Pick an existing `SnDdb.db` and incrementally merge it into the active
    /// profile's S&D database (adds areas/mobs/history we don't already have).
    private func importSearchAndDestroyDatabase() {
        guard worlds.activeProfileID != nil else {
            Task { await session.echoSystemNote("[S&D] Connect to a world first, then import.") }
            return
        }
        let panel = NSOpenPanel()
        // SQLite .db files don't conform to UTType.database (public.database),
        // which greys them out; match by extension like the mapper picker.
        panel.allowedContentTypes = [UTType(filenameExtension: "db") ?? .data]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Search & Destroy database (SnDdb.db) to import."
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let source = panel.url else { return }
        let accessing = source.startAccessingSecurityScopedResource()
        Task {
            defer { if accessing { source.stopAccessingSecurityScopedResource() } }
            do {
                let url = try SearchAndDestroyStore.defaultStoreURL()
                let store = try SearchAndDestroyStore(url: url)
                let summary = try store.importIncremental(from: source)
                await session.echoSystemNote(
                    summary.isEmpty
                        ? "[S&D] Import: nothing new — already had everything in that file."
                        : "[S&D] Import: added \(summary.mobs) mobs, \(summary.areas) areas, "
                        + "\(summary.keywords) keywords, \(summary.history) history rows."
                )
            } catch {
                await session.echoSystemNote(
                    "[S&D] Import failed — that file may not be a Search & Destroy database."
                )
            }
        }
    }
}

extension ContentView {
    /// Send a pasted multi-line command buffer in order from one async task.
    func sendBatch(_ commands: [String]) {
        Task {
            for command in commands {
                try? await session.send(command)
            }
        }
    }

    /// Tear `kind` out of the dock into its own window.
    func detach(_ kind: PanelKind) {
        layout.detach(kind)
        openWindow(value: kind)
    }

    /// Map a panel kind to its live view (the layout engine supplies chrome).
    func panelContent(_ kind: PanelKind) -> AnyView {
        switch kind {
        case .output: AnyView(gameColumn)
        case .map: AnyView(MapPanelView(model: map))
        case .asciiMap: AnyView(MapView(model: asciiMap))
        case .channels: AnyView(ChatView(
                model: chat,
                onHealthSnapshot: fullAttributionTextHealthRecorder
            ))
        case .hunt: AnyView(SearchAndDestroyPanelView(model: snd))
        case .consider: AnyView(ConsiderPanelView(model: consider))
        default: auxPanelContent(kind)
        }
    }

    /// The remaining panel kinds (split from `panelContent` to stay within the
    /// per-function complexity budget).
    private func auxPanelContent(_ kind: PanelKind) -> AnyView {
        switch kind {
        case .info: AnyView(InfoPanel(state: gmcp))
        case .group: AnyView(GroupPanel(state: gmcp, onCommand: { command in
                Task { try? await session.send(command) }
            }))
        case .help: AnyView(HelpPanelView(model: help))
        case .market: AnyView(MarketPanelView(model: market))
        case .levels: AnyView(LevelDBPanelView(model: levels))
        case .commandBar: AnyView(CommandBarView(scripts: scripts, onOpenEditor: {
                openWindow(id: ProtelesApp.scriptsWindowID)
                scripts.requestButtonsTab()
            }))
        default: AnyView(EmptyView())
        }
    }
}
