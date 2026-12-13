import Foundation
import MudAppCore
import MudCore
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

    /// The performance instruments (MudAppCore, shared with macOS): stall,
    /// slow-frame and summary notes in the transcript (I3, #97).
    @ObservationIgnored let diagnostics = PerformanceDiagnostics()

    /// Version, build and git provenance, as recordings print them.
    let build = BuildInfo.current()

    var session: SessionController {
        appSession.session
    }

    var worlds: WorldsModel {
        appSession.worlds
    }

    // MARK: - Actions

    /// Make `profile` the active world, load its scripts and connect with its
    /// autologin plan: the same steps as the macOS Worlds window.
    func connect(to profile: WorldProfile) async {
        await worlds.setActive(profile.id)
        SessionLogFiles.context.worldName = profile.name
        let plan = worlds.autologinPlan(for: profile)
        await session.disconnect()
        await appSession.scripts.load(forProfile: profile.id)
        try? await session.connect(to: profile.endpoint, autologin: plan)
    }

    /// Reconnect to the active world.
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
