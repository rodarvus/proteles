import MudAppCore
import MudCore
import MudOutputView_iOS
import MudUI
import SwiftUI

/// The connected screen (I1, #95): the game output with the controls over
/// it, the vitals and the command field below, and a toolbar with the world,
/// the connection state, Disconnect (or Reconnect, after a drop) and the ⋯
/// menu. The controls (I5, D-139): the action group and the peek rail, each
/// where the player placed it (per device), and the open peek's card (per
/// world).
struct SessionScreen: View {
    let model: ClientModel
    let live: SessionLiveState
    /// The "you were away" banner's source (I2).
    let lifecycle: LifecycleDriver?
    /// Called after a user disconnect: back to the world list.
    let onLeave: () -> Void
    @State private var showsWorlds = false
    @State private var showsSettings = false
    /// The Mac's Scripts and Plugins screens, as sheets (I8, D-142).
    @State private var showsScripts = false
    @State private var showsPlugins = false
    /// The output's text size, remembered on this device; 0 means the
    /// device's default (I3).
    @AppStorage("outputFontSize") private var storedFontSize = 0.0
    /// Bare keys on a hardware keyboard send movement while the line is empty
    /// (the Mac's Navigation Mode, ⌥⌘N).
    @AppStorage("navigationMode") private var navigationMode = false
    /// Keep the sent command in the field, selected, so Return resends it
    /// (the Mac's setting, under the same key).
    @AppStorage("autoRepeatCommand") private var keepLastCommand = false
    /// Whether the software keyboard is up: a group anchored at the bottom
    /// hides while it is (D-139).
    @State private var keyboard = KeyboardObserver()
    /// This world's peek state: which peek is open, and its size.
    @State private var layout = SessionLayout()
    /// Where the controls sit on this device.
    @State private var controls = ControlLayout.load(for: Self.device)
    @State private var arranging = false
    /// Whether the output follows the newest line; ⤓ shows while it doesn't.
    @State private var outputFollowing = true

    private static var device: ControlLayout.Device {
        UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MudOutputView(
                    store: model.session.scrollbackStore,
                    fontSize: fontSize,
                    onFrameFlush: { [model] stats in
                        model.diagnostics.noteFrame(stats, session: model.session)
                    },
                    onNote: { [model] note in
                        Task { await model.session.recordNote(note) }
                    },
                    onCommand: { [model] command in model.send(command) },
                    onFontSizeChange: { storedFontSize = Double($0) },
                    returnToNewest: model.returnToNewest,
                    onFollowingChange: { outputFollowing = $0 }
                )
                .overlay {
                    // Not while the player is still at the game's questions:
                    // none of them does anything yet (#127).
                    if !model.arrival.isByHand {
                        SessionControlsLayer(
                            model: model,
                            live: live,
                            layout: $layout,
                            controls: $controls,
                            arranging: $arranging,
                            device: Self.device,
                            keyboardUp: keyboard.softwareKeyboardVisible
                        )
                    }
                }
                .overlay(alignment: .bottom) { newestLineButton }
                LoginQuestionView(live: live, font: MudOutputView.font(ofSize: fontSize))
                // Just above the input, as on the Mac (D-139). The vitals sent
                // while a character is being created mean nothing (#127).
                if !model.arrival.isByHand {
                    SessionHUD(state: live.connectionState, gmcp: live.gmcp)
                        .accessibilityIdentifier("session-hud")
                }
                if let answers = model.arrival.answers {
                    AnswerRow(answers: answers) { model.send($0) }
                }
                CommandInputBar(controller: model.commandLine)
            }
            .navigationTitle(worldName)
            .navigationSubtitle(stateText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .overlay(alignment: .top) { resumeBanner }
            .overlay(alignment: .top) { saveLoginCard }
        }
        .task(id: model.worlds.activeProfile?.id) {
            if let world = model.worlds.activeProfile?.id {
                layout = SessionLayout.load(world: world)
            }
        }
        .onChange(of: layout) { _, layout in
            if let world = model.worlds.activeProfile?.id {
                layout.save(world: world)
            }
        }
        .onChange(of: controls) { _, controls in controls.save() }
        .onChange(of: layout.openPeek == .consider, initial: true) { _, open in
            model.watchConsider(open)
        }
        // Said again as the connection changes: a peek saved open can appear
        // before the Consider feature has registered at launch.
        .onChange(of: live.connectionState) {
            if layout.openPeek == .consider { model.watchConsider(true) }
        }
        .onDisappear { model.watchConsider(false) }
        .modifier(SessionObservers(
            model: model,
            live: live,
            keyboard: keyboard,
            keepLastCommand: keepLastCommand
        ))
        .modifier(ArrivalGuide(model: model, live: live))
        .task { wireCommandLine() }
        .sheet(isPresented: $showsWorlds) {
            ConnectionManagerView(model: model.worlds) { profile in
                Task { await model.connect(to: profile) }
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsSheet(model: model, cuePlayer: live.cuePlayer)
        }
        // Page-sized: room on an iPad for the list beside its editor.
        .sheet(isPresented: $showsScripts) {
            ScriptsView(model: model.appSession.scripts)
                .presentationSizing(.page)
        }
        .sheet(isPresented: $showsPlugins) {
            PluginsView(model: model.appSession.plugins)
                .presentationSizing(.page)
                .task { await model.preparePlugins() }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            // Icons, as bar items usually are on iOS 26: the text versions
            // failed the audit's contrast check over the output (#105). The
            // labels are what VoiceOver and the Large Content Viewer show.
            if live.connectionState == .disconnected {
                Button {
                    Task { await model.reconnect() }
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                }
                .accessibilityIdentifier("connect-button")
            } else {
                Button {
                    Task { await model.disconnect() }
                    onLeave()
                } label: {
                    Label("Disconnect", systemImage: "xmark")
                }
                .accessibilityIdentifier("disconnect-button")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    showsWorlds = true
                } label: {
                    Label("Worlds", systemImage: "globe")
                }
                Button {
                    showsSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("settings-sheet")
                Button {
                    showsScripts = true
                } label: {
                    Label("Scripts", systemImage: "bolt")
                }
                .accessibilityIdentifier("scripts-sheet")
                Button {
                    showsPlugins = true
                } label: {
                    Label("Plugins", systemImage: "puzzlepiece.extension")
                }
                .accessibilityIdentifier("plugins-sheet")
                Toggle(isOn: $navigationMode) {
                    Label("Navigation Mode", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                }
                Toggle(isOn: $keepLastCommand) {
                    Label("Keep Last Command", systemImage: "arrow.uturn.backward")
                }
                Button {
                    layout.close()
                    arranging = true
                } label: {
                    Label("Arrange Controls", systemImage: "rectangle.3.group")
                }
                .accessibilityIdentifier("arrange-controls")
                Button {
                    model.setupImport.showsPicker = true
                } label: {
                    Label("Import from Mac…", systemImage: "square.and.arrow.down")
                }
                Section("Text Size") {
                    Button {
                        resize(by: 1)
                    } label: {
                        Label("Larger Text", systemImage: "textformat.size.larger")
                    }
                    .disabled(fontSize >= MudOutputView.fontSizeRange.upperBound)
                    Button {
                        resize(by: -1)
                    } label: {
                        Label("Smaller Text", systemImage: "textformat.size.smaller")
                    }
                    .disabled(fontSize <= MudOutputView.fontSizeRange.lowerBound)
                    Button {
                        storedFontSize = 0
                    } label: {
                        Label("Default Size", systemImage: "textformat.size")
                    }
                    .disabled(storedFontSize == 0)
                }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("session-menu")
        }
    }

    @ViewBuilder
    private var saveLoginCard: some View {
        if let login = model.arrival.offer {
            SaveLoginCard(character: login.character) {
                Task {
                    await model.arrival.acceptOffer(
                        for: model.worlds.activeProfile, worlds: model.worlds, session: model.session
                    )
                }
            } onDecline: {
                model.arrival.declineOffer()
            }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var resumeBanner: some View {
        if let banner = live.resumeBanner ?? lifecycle?.banner {
            Text(banner)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.thinMaterial, in: Capsule())
                .padding(.top, 8)
        }
    }

    /// ⤓: back to the newest line, shown only while scrolled up
    /// (DESIGN_IOS §6). Centred, clear of the controls at the sides.
    @ViewBuilder private var newestLineButton: some View {
        if !outputFollowing {
            Button { model.jumpToNewest() } label: {
                // The peek rail's round buttons' look.
                Image(systemName: "arrow.down.to.line")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color(white: 0.22).opacity(0.85)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Newest line")
            .accessibilityHint("Scrolls the output to the newest line")
            .accessibilityIdentifier("newest-line")
            .padding(.bottom, 12)
            .transition(.opacity)
        }
    }

    /// Connect the command line to the session: sending, the completion
    /// vocabulary, the user's key layers, and script edits of the line.
    private func wireCommandLine() {
        let line = model.commandLine
        let scripts = model.appSession.scripts
        let session = model.session
        model.useActiveWorldHistory()
        line.onSubmit = { [model, lifecycle] command in
            lifecycle?.dismissBanner()
            model.send(command)
        }
        line.vocabulary = { [live] in live.completionVocabulary(scripts: scripts) }
        line.isServerEchoing = { session.isServerEchoing }
        line.onMacroKey = { chord, inputIsEmpty in
            MacroKeyDispatch.handle(
                chord,
                context: MacroContext(
                    inputIsEmpty: inputIsEmpty,
                    navigationModeOn: UserDefaults.standard.bool(forKey: "navigationMode")
                ),
                scripts: scripts,
                session: session
            )
        }
        line.bind(edits: session.commandInputEdits)
    }

    /// The output's text size: the remembered one, else the device default.
    private var fontSize: CGFloat {
        storedFontSize == 0 ? MudOutputView.defaultFontSize : CGFloat(storedFontSize)
    }

    private func resize(by step: CGFloat) {
        let range = MudOutputView.fontSizeRange
        storedFontSize = Double(min(max(fontSize + step, range.lowerBound), range.upperBound))
    }

    private var worldName: String {
        let name = model.worlds.activeProfile?.name ?? ""
        return name.isEmpty ? "Proteles" : name
    }

    private var stateText: String {
        switch live.connectionState {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting…"
        case .connected: "Connected"
        case .reconnecting: "Reconnecting…"
        }
    }
}

/// The session screen's observers that don't touch its layout: the command
/// line's settings, the keyboard notes, and the starter page on connect.
private struct SessionObservers: ViewModifier {
    let model: ClientModel
    let live: SessionLiveState
    let keyboard: KeyboardObserver
    let keepLastCommand: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: keepLastCommand, initial: true) { _, keep in
                model.commandLine.keepLastCommand = keep
            }
            .onChange(of: live.serverEchoing, initial: true) { _, echoOff in
                model.commandLine.echoOff = echoOff
            }
            // Keyboard changes resize the output; noted so a recording can tie
            // a main-thread stall to one (I4 sitting, 2026-12-14).
            .onChange(of: keyboard.softwareKeyboardVisible) { _, visible in
                Task {
                    await model.session.recordNote("keyboard: on-screen keyboard \(visible ? "up" : "down")")
                }
            }
            .onChange(of: keyboard.hardwareKeyboardConnected) { _, connected in
                Task {
                    await model.session
                        .recordNote("keyboard: hardware keyboard \(connected ? "connected" : "disconnected")")
                }
            }
            .onChange(of: live.connectionState, initial: true) { _, state in
                if state == .connected {
                    Task { await model.seedStarterButtonsIfNeeded() }
                }
            }
    }
}
