import MudAppCore
import MudCore
import MudUI
import SwiftUI

/// The app's one window: the world list until a session starts, then the
/// session screen until the user disconnects.
///
/// The session wiring (MudAppCore) runs here, above both screens, so the
/// connection state, resume, GMCP model, notifications, cues and speech keep
/// running whichever screen is showing, exactly as macOS's `ContentView`
/// runs it.
struct RootView: View {
    let model: ClientModel
    @State private var live = SessionLiveState()
    /// Leaving the app and coming back (I2); made once the view is up.
    @State private var lifecycle: LifecycleDriver?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(PerformanceDiagnosticsDefaults.key)
    private var performanceMode = PerformanceDiagnosticsDefaults.defaultMode
    /// Whether the session screen is up. It comes up when a connection
    /// starts and stays through a dropped link (so the reader keeps the
    /// output and can reconnect). Disconnect takes it down, and so does
    /// leaving the app after a `quit` (``SessionLifecycle``).
    @State private var showsSession = Self.uiTestArguments.contains(Self.uiTestSessionScreen)

    /// UI-test launch arguments (the accessibility audit, #105): `-ProtelesUITest`
    /// never connects at launch; `-ProtelesUITestSessionScreen` also opens on
    /// the session screen, unconnected, so it can be audited without a network.
    private static let uiTestArguments = Set(ProcessInfo.processInfo.arguments)
    private static let uiTest = "-ProtelesUITest"
    private static let uiTestSessionScreen = "-ProtelesUITestSessionScreen"
    /// Opens on the start screen, whatever this device has done before.
    private static let uiTestStartScreen = "-ProtelesUITestStartScreen"

    /// The worlds are read from disk just after launch; until then neither
    /// the start screen nor the list is known to be right.
    @State private var hasLoadedWorlds = false
    @AppStorage(StartScreenRule.hasPlayedKey) private var hasPlayed = false

    private var showsStart: Bool {
        guard !Self.uiTestArguments.contains(Self.uiTest) else {
            return Self.uiTestArguments.contains(Self.uiTestStartScreen)
        }
        return StartScreenRule.isDue(worlds: model.worlds.profiles, hasPlayed: hasPlayed)
    }

    var body: some View {
        Group {
            if showsSession {
                SessionScreen(model: model, live: live, lifecycle: lifecycle) { showsSession = false }
            } else if !hasLoadedWorlds {
                Color(uiColor: .systemBackground).ignoresSafeArea()
            } else if showsStart {
                StartScreen(
                    model: model,
                    onCreate: { startSession { await model.createCharacter() } },
                    onLogIn: { login in startSession { await model.logIn(login) } },
                    onConnect: { profile in startSession { await model.connect(to: profile) } }
                )
            } else {
                WorldListScreen(model: model) { profile in
                    startSession { await model.connect(to: profile) }
                }
            }
        }
        .sessionWiring(model.appSession, live: live)
        .modifier(SetupImportPresenter(flow: model.setupImport, model: model, live: live))
        // An import replaces the worlds: back to the list to pick one.
        .onChange(of: model.setupImport.completedImports) {
            showsSession = false
            // An import may bring Search and Destroy across.
            model.snd.isInstalled = SearchAndDestroyAssets.isInstalled
        }
        .onChange(of: live.connectionState) { _, state in
            if state != .disconnected { showsSession = true }
            lifecycle?.connectionChanged(to: state)
        }
        .onChange(of: scenePhase) { _, phase in
            lifecycle?.scenePhaseChanged(to: phase)
        }
        .task {
            let driver = LifecycleDriver(model: model, live: live)
            driver.onShowWorlds = { showsSession = false }
            lifecycle = driver
            await launch()
        }
        // The performance instruments (I3, #97): in full in builds before 1.0,
        // the Mac's default after (`ProtelesApp.registerDefaults`), and
        // changed under About ▸ Diagnostics (D-150).
        .task(id: performanceMode) {
            model.diagnostics.syncMode(performanceMode, session: model.session)
        }
        .task { await model.diagnostics.monitorMainThreadStalls(session: model.session) }
        .task { await model.runSearchAndDestroy() }
        .task { await model.runConsider() }
        .task { await model.runGlobalQuests() }
        .task { await model.arrival.followAnswers(model.session.arrival) }
        .task { await model.arrival.followEntries(model.session.arrival) }
        .task { await model.arrival.followTypedLogins(model.session.arrival) }
        .task { await model.runUserCommands() }
        .task { await model.diagnostics.probeLoop(session: model.session) }
        .task { await model.diagnostics.renderHealthLoop(session: model.session) }
    }

    /// Show the session screen and `connect`.
    private func startSession(_ connect: @escaping () async -> Void) {
        // End editing first (#121): Connect pressed straight after typing a
        // password left the world editor's Password field focused as the
        // screen changed, and the keyboard bar kept offering the saved
        // password to the command field.
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
        showsSession = true
        Task { await connect() }
    }

    /// Load the worlds, then resume a session the app was in when it last
    /// quit, or autoconnect the active world if it asks to.
    private func launch() async {
        // CAPTURE-PANELS STOPGAP (#110): no Help or Marketplace view on iOS
        // yet, so keep `help` and market output in the main output.
        await model.session.withholdCapturePanels()
        await model.session.trackGlobalQuests()
        await model.session.guideArrival()
        StartScreenRule.adoptEarlierPlay(.standard)
        model.worlds.opensOnList = UIDevice.current.userInterfaceIdiom == .phone
        await model.worlds.load()
        hasLoadedWorlds = true
        guard !Self.uiTestArguments.contains(Self.uiTest) else { return }
        await live.resumeOrAutoconnect(model.appSession)
    }
}

/// The world list (`ConnectionManagerView`, shared with macOS) as the
/// disconnected screen, with the About sheet in reach.
private struct WorldListScreen: View {
    let model: ClientModel
    let onConnect: (WorldProfile) -> Void
    @State private var showsAbout = false

    var body: some View {
        ConnectionManagerView(model: model.worlds, onConnect: onConnect)
            // A bar of its own below the list, so it never covers a row.
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button {
                        model.setupImport.showsPicker = true
                    } label: {
                        Label("Import from Mac…", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("import-setup-button")
                    Spacer()
                    Button {
                        showsAbout = true
                    } label: {
                        Label("About", systemImage: "info.circle")
                    }
                    .accessibilityIdentifier("about-button")
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .sheet(isPresented: $showsAbout) {
                AboutSheet(model: model)
            }
    }
}
