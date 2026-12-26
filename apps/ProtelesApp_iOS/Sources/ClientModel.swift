import Foundation
import MudAppCore
import MudCore
import MudOutputView_iOS
import MudUI
import Observation

/// The iOS app's model (I1, #95): the shared session stack, the connect and
/// send actions the screens call, and the build facts the Diagnostics sheet
/// shows.
///
/// The `AppSession` is constructed exactly as on macOS, with no platform
/// providers yet (dialogs, clipboard and the miniwindow menu arrive with the
/// UI phases).
@MainActor
@Observable
final class ClientModel {
    /// The shared session stack. Held for the app's lifetime.
    /// iOS resume: a relaunch within a day of a session that ended while
    /// connected reconnects by itself (I2, D of the proposal).
    @ObservationIgnored let appSession = AppSession(
        providers: .init(dialog: nil, clipboard: nil, miniWindowMenu: nil),
        resumePolicy: .afterSuspension
    )

    /// Search and Destroy's hunt, for its peek (D-144, #124).
    @ObservationIgnored let snd = SnDPanelModel()

    /// The room's mobs, for the Consider peek (D-146).
    @ObservationIgnored let consider = ConsiderPanelModel()

    /// A player's way into the game (#127).
    @ObservationIgnored let arrival = ArrivalModel()

    /// Importing the Mac's setup (I8, D-142).
    @ObservationIgnored let setupImport = SetupImportFlow()

    /// The performance instruments (MudAppCore, shared with macOS): stall,
    /// slow-frame and summary notes in the transcript (I3, #97).
    @ObservationIgnored let diagnostics = PerformanceDiagnostics()

    /// The command line (I4, #98): history, completion and the stash, one for
    /// the app, with the active world's history.
    @ObservationIgnored let commandLine = CommandLineController()

    /// Version, build and git provenance, as recordings print them.
    let build = BuildInfo.current()

    var session: SessionController {
        appSession.session
    }

    var worlds: WorldsModel {
        appSession.worlds
    }

    // MARK: - Actions

    /// Start a new character in the active world, from the start screen.
    func createCharacter() async {
        guard let active = worlds.activeProfile else { return }
        await connect(to: active, autologin: .newCharacter)
    }

    /// Log in from the start screen, saving the login if asked to.
    func logIn(_ login: LogInSheet.Login) async {
        guard let active = worlds.activeProfile else { return }
        if login.remembers {
            await worlds.saveLogin(character: login.character, password: login.password, for: active.id)
        }
        let plan = AutologinPlan(username: login.character, password: login.password)
        await connect(to: worlds.activeProfile ?? active, autologin: plan)
    }

    /// Make `profile` the active world, load its scripts and connect with its
    /// autologin plan (or the one given): the same steps as the macOS Worlds
    /// window.
    func connect(to profile: WorldProfile, autologin: AutologinPlan? = nil) async {
        await worlds.setActive(profile.id)
        useActiveWorldHistory()
        SessionLogFiles.context.worldName = profile.name
        let plan = autologin ?? worlds.autologinPlan(for: profile)
        await session.disconnect()
        await appSession.scripts.load(forProfile: profile.id)
        try? await session.connect(to: profile.endpoint, autologin: plan)
    }

    /// Point the command line at the active world's saved history.
    func useActiveWorldHistory() {
        commandLine.useHistory(at: worlds.activeProfile.flatMap {
            try? ProtelesPaths.commandHistoryFile(profileID: $0.id)
        })
    }

    /// Give the active world's character the Aardwolf starter page the first
    /// time its button bar is empty (D-136, I4). Once per world: a player who
    /// later deletes every button isn't given them back.
    func seedStarterButtonsIfNeeded() async {
        guard let profile = worlds.activeProfile else { return }
        let scripts = appSession.scripts
        // The movement pad moves now (D-137): drop the first starter page's
        // direction buttons, where they're still exactly as shipped.
        if scripts.buttonBar.removingFirstStarterDirections() != nil {
            await scripts.updateButtonBar { bar in
                if let cleaned = bar.removingFirstStarterDirections() { bar = cleaned }
            }
        }
        let key = "starterButtonsSeeded.\(profile.id.uuidString)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        if scripts.buttonBar.isEmpty {
            await scripts.updateButtonBar { $0 = .aardwolfStarter() }
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Reconnect to the active world.
    /// Point the Plugins sheet at the active world, as the Mac's Plugins
    /// window does when it opens: per-world switches, and a core-feature
    /// change reloads the world's scripts (D-107).
    func preparePlugins() async {
        guard let id = worlds.activeProfileID else { return }
        let plugins = appSession.plugins
        let scripts = appSession.scripts
        await plugins.prepare(profileID: id)
        plugins.resyncWorld = { await scripts.load(forProfile: id) }
        await plugins.refreshNative()
        await plugins.refresh()
    }

    /// Feed Search and Destroy's published state to its peek, and run the
    /// peek's buttons through S&D's aliases, as the Mac's panel does. Runs
    /// for the app's lifetime.
    func runSearchAndDestroy() async {
        let session = session
        snd.onCommand = { command in Task { try? await session.send(command) } }
        snd.onScan = { Task { await session.scanSearchAndDestroy() } }
        snd.isInstalled = SearchAndDestroyAssets.isInstalled
        for await json in session.publishedModels {
            snd.update(json: json)
        }
    }

    /// Feed the native Consider feature's list to its peek, and run the
    /// peek's buttons, as the Mac's panel does.
    func runConsider() async {
        consider.onCommand = { [weak self] in self?.send($0) }
        for await snapshot in session.publishedConsider {
            consider.update(snapshot)
        }
    }

    /// The Consider peek opened or closed: open, its list keeps itself current.
    func watchConsider(_ watched: Bool) {
        let session = session
        Task { await session.setConsiderWatched(watched) }
    }

    /// Take a custom exit from the row under the pad.
    func takeCustomExit(_ command: String) {
        let session = session
        Task { try? await session.takeCustomExit(command) }
    }

    /// Each change returns the output to the newest line (DESIGN_IOS §6).
    var returnToNewest = MudOutputView.ReturnToNewest()

    /// Every command the player sends returns the output to the newest line.
    func runUserCommands() async {
        for await _ in session.userCommands {
            returnToNewest = returnToNewest.next("send")
        }
    }

    /// The ⤓ button.
    func jumpToNewest() {
        returnToNewest = returnToNewest.next("newest-line button")
    }

    /// Global quests you can join (D-144), for the S&D card and badge.
    func runGlobalQuests() async {
        for await quests in session.joinableGlobalQuests {
            snd.joinableGlobalQuest = quests.first
        }
    }

    func reconnect() async {
        guard let active = worlds.activeProfile else { return }
        await connect(to: active)
    }

    /// A user disconnect: no autoreconnect, and the resume breadcrumb is
    /// dropped.
    func disconnect() async {
        await session.disconnect()
    }

    /// Send one typed command, exactly as typed.
    func send(_ command: String) {
        let session = session
        Task { try? await session.send(command) }
    }

    // MARK: - Diagnostics

    /// Whether the Lua runtime started (`AppSession.scriptEngine` is nil when
    /// it failed to initialise).
    var luaStarted: Bool {
        appSession.scriptEngine != nil
    }

    /// Native plugins registered so far. Registration runs on its own task, so
    /// this climbs to its final count shortly after launch; `nil` until the
    /// first reading.
    private(set) var nativePluginCount: Int?

    /// Whether ``nativePluginCount`` has stopped changing.
    private(set) var pluginCountSettled = false

    /// The data home (`ProtelesPaths.home()`): the app's `Documents/`, shown in
    /// the Files app. A description of the error when it can't be resolved.
    let dataFolder: String = {
        do { return try ProtelesPaths.home().path } catch { return "unavailable: \(error)" }
    }()

    /// Poll the native-plugin listing until the count holds steady for a few
    /// readings (or about five seconds pass).
    func watchPluginRegistration() async {
        guard !pluginCountSettled else { return }
        guard let engine = appSession.scriptEngine else {
            pluginCountSettled = true
            return
        }
        var steadyReadings = 0
        for _ in 0..<100 {
            let count = await engine.nativePluginListing().count
            steadyReadings = (count == nativePluginCount && count > 0) ? steadyReadings + 1 : 0
            nativePluginCount = count
            if steadyReadings >= 5 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        pluginCountSettled = true
    }
}
