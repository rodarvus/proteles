import Foundation
import MudAppCore
import MudCore
import Observation

/// What the diagnostic shell reports about the session stack (I0b, #94).
///
/// Built once, at launch. The `AppSession` is constructed exactly as on macOS,
/// with no platform providers yet (dialogs, clipboard and the miniwindow menu
/// arrive with the UI phases). Nothing connects: that is I1.
@MainActor
@Observable
final class ShellModel {
    /// The shared session stack. Held for the app's lifetime.
    @ObservationIgnored let appSession = AppSession(
        providers: .init(dialog: nil, clipboard: nil, miniWindowMenu: nil)
    )

    /// Version, build and git provenance, as recordings print them.
    let build = BuildInfo.current()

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
