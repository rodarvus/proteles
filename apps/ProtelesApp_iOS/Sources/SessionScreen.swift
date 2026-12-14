import MudAppCore
import MudCore
import MudOutputView_iOS
import MudUI
import SwiftUI

/// The connected screen (I1, #95): the game output filling the space, the
/// command field above the keyboard, and a toolbar with the world, the
/// connection state, Disconnect (or Reconnect, after a drop), Worlds and
/// Diagnostics.
struct SessionScreen: View {
    let model: ClientModel
    let live: SessionLiveState
    /// The "you were away" banner's source (I2).
    let lifecycle: LifecycleDriver?
    /// Called after a user disconnect: back to the world list.
    let onLeave: () -> Void
    @State private var showsWorlds = false
    @State private var showsDiagnostics = false
    /// The output's text size, remembered on this device; 0 means the
    /// device's default (I3).
    @AppStorage("outputFontSize") private var storedFontSize = 0.0
    /// Bare keys on a hardware keyboard send movement while the line is empty
    /// (the Mac's Navigation Mode, ⌥⌘N).
    @AppStorage("navigationMode") private var navigationMode = false
    /// Keep the sent command in the field, selected, so Return resends it
    /// (the Mac's setting, under the same key).
    @AppStorage("autoRepeatCommand") private var keepLastCommand = false
    /// Whether the software keyboard is up: the button tray shows while it
    /// isn't (DESIGN_IOS.md §4).
    @State private var keyboard = KeyboardObserver()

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
                    onFontSizeChange: { storedFontSize = Double($0) }
                )
                // The tray floats over the output's corner, translucent, rather
                // than taking a band of the screen (#116).
                .overlay(alignment: .bottomTrailing) {
                    if !keyboard.softwareKeyboardVisible {
                        ButtonTrayView(
                            scripts: model.appSession.scripts,
                            exits: model.appSession.actionableState.state.exits,
                            onPadCommand: { model.send($0) },
                            onReplaceInput: { model.commandLine.recall($0) }
                        )
                    }
                }
                CommandInputBar(controller: model.commandLine)
            }
            .navigationTitle(worldName)
            .navigationSubtitle(stateText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .overlay(alignment: .top) { resumeBanner }
        }
        .task { wireCommandLine() }
        .onChange(of: keepLastCommand, initial: true) { _, keep in
            model.commandLine.keepLastCommand = keep
        }
        .onChange(of: live.serverEchoing, initial: true) { _, echoOff in
            model.commandLine.echoOff = echoOff
        }
        // Keyboard changes resize the output; noted so a recording can tie a
        // main-thread stall to one (I4 sitting, 2026-12-14).
        .onChange(of: keyboard.softwareKeyboardVisible) { _, visible in
            Task { await model.session.recordNote("keyboard: on-screen keyboard \(visible ? "up" : "down")") }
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
        .sheet(isPresented: $showsWorlds) {
            ConnectionManagerView(model: model.worlds) { profile in
                Task { await model.connect(to: profile) }
            }
        }
        .sheet(isPresented: $showsDiagnostics) {
            DiagnosticsView(model: model)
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
                    showsDiagnostics = true
                } label: {
                    Label("Diagnostics", systemImage: "info.circle")
                }
                Toggle(isOn: $navigationMode) {
                    Label("Navigation Mode", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                }
                Toggle(isOn: $keepLastCommand) {
                    Label("Keep Last Command", systemImage: "arrow.uturn.backward")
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
