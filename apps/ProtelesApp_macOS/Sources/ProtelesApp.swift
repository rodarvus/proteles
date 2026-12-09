import AppKit
import MudAppCore
import MudCore
import MudOutputView_macOS
import MudUI
import SwiftUI

@main
struct ProtelesApp: App {
    /// The session and everything built around it (MudAppCore, I0b): the
    /// session, its Lua engine, the native plugins, persistence, resume, and
    /// the models the windows bind to. Built once in `init`.
    private let appSession: AppSession

    /// The app-level session (``AppSession/session``), held directly because
    /// most scenes below take it.
    private let session: SessionController

    /// Session-resume (#42): the breadcrumb store and the fresh launch token
    /// (``AppSession/resumeStore`` / ``AppSession/resumeToken``).
    private let resumeStore: ResumeTokenStore?
    private let resumeToken: ResumeToken?

    /// Sparkle auto-updater (#23). Started at launch; drives the "Check for
    /// Updates…" menu item and background checks.
    @StateObject private var updater = Updater()

    /// Profile collection + active-world selection, bridged to SwiftUI.
    @State var worlds: WorldsModel

    /// Captured chat (`comm.channel`), bridged to SwiftUI.
    @State private var chat: ChatModel

    /// The active world's triggers/aliases/timers, bridged to SwiftUI and
    /// kept in sync with the live session.
    @State private var scripts: ScriptsModel

    /// The active world's installed MUSHclient plugins (Plugins window).
    @State private var plugins: PluginsModel

    /// Script diagnostics + REPL (Lua Console window).
    @State private var luaConsole: LuaConsoleModel

    /// The graphical GMCP map (docked Map panel).
    @State private var map: MapPanelModel

    /// The captured ASCII "text map" (docked Text Map panel).
    @State private var asciiMap: MapModel

    /// The Search-and-Destroy panel model (docked S&D panel).
    @State private var snd = SnDPanelModel()

    /// The Consider panel model (floating room-mob list).
    @State private var consider = ConsiderPanelModel()

    /// The live actionable state, for the State inspector (S0b, #84).
    @State var actionableState: ActionableStateModel

    /// Main-window tiled-dock layout (UI revamp — docs/UI_REVAMP.md).
    @State private var layout = LayoutStore()

    /// In-game Help panel model (shared by the docked + detached Help views).
    @State private var help = HelpPanelModel()
    @State private var market = MarketPanelModel()
    @State private var levels = LevelDBPanelModel()
    /// MUSHclient import flow (File ▸ Import from MUSHclient…).
    @State var importModel = MUSHclientImportModel()
    @State private var pluginDBs = PluginDatabasesModel()

    /// AppKit hooks for menu surgery the SwiftUI command API can't fully do
    /// (stripping the empty Format menu with deterministic timing).
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Import hand-editable preferences (Settings/preferences.json) into
        // UserDefaults before any @AppStorage view reads them, then mirror
        // changes back (#43).
        PreferencesFile.shared.start()
        ThemeStore.shared.load()

        // The session, engine, native plugins, persistence and resume — the
        // same construction, in the same order, now shared with iOS.
        let appSession = AppSession(providers: .init(
            dialog: makeScriptDialogProvider(),
            clipboard: makeClipboardProvider(),
            miniWindowMenu: MiniWindowMenuProviderFactory.make()
        ))
        self.appSession = appSession
        session = appSession.session
        resumeStore = appSession.resumeStore
        resumeToken = appSession.resumeToken
        _worlds = State(initialValue: appSession.worlds)
        _chat = State(initialValue: appSession.chat)
        _scripts = State(initialValue: appSession.scripts)
        _plugins = State(initialValue: appSession.plugins)
        _luaConsole = State(initialValue: appSession.luaConsole)
        _map = State(initialValue: appSession.map)
        _asciiMap = State(initialValue: appSession.asciiMap)
        _actionableState = State(initialValue: appSession.actionableState)

        // Single-session client: no window tabbing, so the "Show Tab Bar" /
        // "Show All Tabs" menu items don't clutter the menu bar.
        NSWindow.allowsAutomaticWindowTabbing = false

        Self.wireTerminationSave(appSession)

        // Opt-in crash/hang diagnostics (MetricKit): subscribe iff the user has
        // enabled it. MetricKit delivers any pending payload shortly after launch.
        #if canImport(MetricKit)
            DiagnosticsController.shared.setEnabled(
                UserDefaults.standard.bool(forKey: DiagnosticsController.enabledKey)
            )
        #endif
    }

    var body: some Scene {
        WindowGroup("Proteles") {
            ContentView(
                appSession: appSession,
                session: session,
                worlds: worlds,
                scripts: scripts,
                plugins: plugins,
                layout: layout,
                chat: chat,
                map: map,
                asciiMap: asciiMap,
                snd: snd,
                consider: consider,
                help: help,
                market: market,
                levels: levels,
                pluginDBs: pluginDBs,
                updater: updater
            )
            .frame(minWidth: 940, minHeight: 500)
            .navigationTitle("Proteles")
            .sheet(isPresented: importSheetBinding) { MUSHclientImportSheet(model: importModel) }
        }
        .windowResizability(.contentSize)
        .commands {
            // Strip auto-generated menu items that don't apply to a MUD client:
            // the Format menu (rich-text styling), File ▸ New (no documents),
            // and the View ▸ Show/Customise Toolbar + sidebar commands.
            CommandGroup(replacing: .textFormatting) {}
            CommandGroup(replacing: .toolbar) {}
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(replacing: .help) {}

            CommandGroup(replacing: .appInfo) {
                Button("About Proteles") {
                    NSApp.orderFrontStandardAboutPanel(
                        options: [
                            .applicationVersion: MudCore.version,
                            .credits: Self.aboutCredits
                        ]
                    )
                }
                Divider()
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheck)
            }
            ProtelesCommands(
                session: session,
                worlds: worlds,
                scripts: scripts,
                plugins: plugins,
                layout: layout,
                resumeStore: resumeStore,
                importFromMUSHclient: presentMUSHclientImport
            )
            CommandGroup(after: .pasteboard) {
                Button("Copy as ANSI Colour Codes") {
                    NSApp.sendAction(#selector(MudTextView.copyWithCodes(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("C", modifiers: [.command, .shift])
                Button("Copy as Aardwolf Colour Codes") {
                    NSApp.sendAction(#selector(MudTextView.copyAsAardwolfCodes(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                Button("Copy as HTML") {
                    NSApp.sendAction(#selector(MudTextView.copyAsHTML(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("h", modifiers: [.command, .option])
            }
            // Debug + Databases menus moved to Settings ▸ Development (the
            // user's call: dev/maintenance tools, not daily-play commands).
        }

        // Preferences (⌘,). SwiftUI adds the standard "Settings…" app-menu item.
        Settings {
            SettingsView(session: session, map: map, snd: snd, pluginDBs: pluginDBs)
        }

        // Detached panels: each torn-out panel gets its own window, keyed by
        // its kind so re-opening the same panel reuses one window.
        WindowGroup(for: PanelKind.self) { $kind in
            if let kind {
                DetachedPanelWindow(
                    kind: kind,
                    session: session,
                    layout: layout,
                    chat: chat,
                    map: map,
                    asciiMap: asciiMap,
                    snd: snd,
                    consider: consider,
                    help: help,
                    market: market,
                    levels: levels,
                    scripts: scripts
                )
            }
        }
        .windowResizability(.contentSize)

        Window("Worlds", id: ProtelesApp.worldsWindowID) {
            ConnectionManagerView(model: worlds) { profile in
                let session = session
                let worlds = worlds
                let scripts = scripts
                Task { @MainActor in
                    await worlds.setActive(profile.id)
                    SessionLogFiles.context.worldName = profile.name
                    let plan = worlds.autologinPlan(for: profile)
                    await session.disconnect()
                    await scripts.load(forProfile: profile.id)
                    try? await session.connect(to: profile.endpoint, autologin: plan)
                }
            }
            .frame(minWidth: 560, minHeight: 360)
        }
        .windowResizability(.contentSize)

        Window("Scripts", id: ProtelesApp.scriptsWindowID) {
            ScriptsView(model: scripts)
        }
        .windowResizability(.contentSize)

        // In-game Help reader: a dedicated, normal-level window (not a dock
        // tile, not a floating panel). Auto-opened by ContentView when a help
        // article is captured; width-capped (~90 chars) since help is
        // pre-wrapped at ~76 columns.
        Window("Help", id: ProtelesApp.helpWindowID) {
            Group {
                if plugins.moduleEnabled(SessionController.helpModuleID) {
                    HelpPanelView(model: help)
                        .navigationTitle("Help")
                }
            }
            // Keep the scene's sizing constraints stable while its disabled
            // branch is empty. Otherwise content-sized windows collapse before
            // dismissWindow runs and macOS persists that minimum geometry.
            .frame(
                minWidth: 520,
                idealWidth: 740,
                maxWidth: 820,
                minHeight: 380,
                idealHeight: 640,
                maxHeight: .infinity
            )
        }
        .defaultSize(width: 740, height: 640)
        .windowResizability(.contentSize)

        Window("Marketplace", id: ProtelesApp.marketWindowID) {
            Group {
                if plugins.moduleEnabled(SessionController.marketplaceModuleID) {
                    MarketPanelView(model: market)
                        .navigationTitle("Marketplace")
                }
            }
            // Marketplace has the same conditional content-sized lifecycle as
            // Help; retain its constraints during teardown for the same reason.
            .frame(minWidth: 760, idealWidth: 900, minHeight: 420, idealHeight: 620)
        }
        .defaultSize(width: 900, height: 620)
        .windowResizability(.contentSize)

        // Leveling analytics: a dedicated, roomy window (not a dock tile) — the
        // four leveldb faces (live HUD / reports / analytics / journey) carry too
        // much to share the cramped dock. Read-only over the plugin's DB.
        Window("Levels", id: ProtelesApp.levelsWindowID) {
            LevelDBPanelView(model: levels)
                .frame(minWidth: 560, idealWidth: 820, minHeight: 420, idealHeight: 680)
                .navigationTitle("Levels")
        }
        .defaultSize(width: 820, height: 680)
        .windowResizability(.contentSize)

        stateInspectorWindow

        Window("Lua Console", id: ProtelesApp.luaConsoleWindowID) {
            LuaConsoleView(model: luaConsole)
                .navigationTitle("Lua Console")
        }
        .defaultSize(width: 640, height: 400)

        Window("Plugins", id: ProtelesApp.pluginsWindowID) {
            PluginsView(model: plugins)
                .task(id: worlds.activeProfileID) {
                    guard let id = worlds.activeProfileID else { return }
                    await plugins.prepare(profileID: id)
                    // A core-feature toggle (D-107) applies by reloading the
                    // world's scripts — the attach/arm gating lives there.
                    let scripts = scripts
                    plugins.resyncWorld = { await scripts.load(forProfile: id) }
                    await plugins.refreshNative()
                    await plugins.refresh()
                }
        }
        .windowResizability(.contentSize)
    }

    static let worldsWindowID = "worlds"
    static let scriptsWindowID = "scripts"
    static let pluginsWindowID = "plugins"
    static let helpWindowID = "help"
    static let marketWindowID = "marketplace"
    static let levelsWindowID = "levels"
    static let luaConsoleWindowID = "luaConsole"

    /// `~/Documents/Proteles/Logs/` — the session-log folder (the "Open Log
    /// Folder" menu item). See ``SessionLogFiles``.
    nonisolated static func logsDirectory() -> URL? {
        SessionLogFiles.logsDirectory()
    }

    /// The current world name for per-world session logs. See ``SessionLogFiles``.
    nonisolated static var logContext: LogContext {
        SessionLogFiles.context
    }

    /// Save plugin state and drain persistence on quit (``AppSession/saveForTermination()``)
    /// — disconnect already saves; quitting while connected must too (`ldb on`
    /// was lost this way). Wired via ``AppDelegate/onTerminate``.
    private static func wireTerminationSave(_ appSession: AppSession) {
        Task { @MainActor in
            AppDelegate.onTerminate = {
                await appSession.saveForTermination()
            }
        }
    }
}

/// Strips the empty "Format" menu AppKit leaves behind even after
/// `CommandGroup(replacing: .textFormatting) {}` — the editable command field
/// still contributes a Font/Text container. SwiftUI installs (and re-installs)
/// the menu bar at times we can't pin down, so a one-shot removal misses; we
/// instead observe `NSMenu` item additions and drop Format whenever it (re)
/// appears. A MUD client has no rich-text formatting.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Runs before termination completes — set by `ProtelesApp.init` to save
    /// plugin state (`OnPluginSaveState` + variable persist), so quitting
    /// while connected doesn't lose state changed since connect (`ldb on`
    /// was lost this way; disconnect already saved, quit didn't).
    @MainActor static var onTerminate: (() async -> Void)?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let hook = Self.onTerminate else { return .terminateNow }
        Self.onTerminate = nil // run once; re-entry terminates immediately
        Task { @MainActor in
            await hook()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_: Notification) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(menuItemAdded),
            name: NSMenu.didAddItemNotification,
            object: nil
        )
        // SwiftUI builds the menu on a detached NSMenu and swaps it into
        // NSApp.mainMenu after launch, so the observer can miss it. Sweep the
        // launch window with a few delayed passes too.
        for delay in [0.0, 0.2, 0.5, 1.0, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.removeFormatMenu()
            }
        }
    }

    func applicationDidBecomeActive(_: Notification) {
        removeFormatMenu()
    }

    @objc private func menuItemAdded() {
        removeFormatMenu()
    }

    private func removeFormatMenu() {
        guard let mainMenu = NSApp.mainMenu,
              let index = mainMenu.items.firstIndex(where: {
                  $0.title == "Format" || $0.submenu?.title == "Format"
              })
        else { return }
        mainMenu.removeItem(at: index)
    }
}
