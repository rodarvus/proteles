import MudCore
import Observation
import SwiftUI

/// `@Observable` bridge for the Search-and-Destroy dock panel: holds the
/// latest model S&D published (via the S2 JSON snapshot). Live feeding from a
/// running S&D instance is wired in the app-integration stage; the render-only
/// panel works off whatever model is set here.
@MainActor
@Observable
public final class SnDPanelModel {
    public private(set) var model: SearchAndDestroyModel?

    /// Run an S&D command (an alias the running plugin handles, e.g. `xcp`,
    /// `nx`, `xgui ref`, or `xcp <index>` for a target click). The app wires
    /// this to live S&D command dispatch; `nil` (the default) makes the
    /// panel's controls inert (render-only, e.g. previews).
    @ObservationIgnored public var onCommand: (@MainActor (String) -> Void)?

    /// Request the "import a SnDdb.db" flow (file picker → incremental merge).
    /// Wired by the app; `nil` hides the affordance's effect.
    @ObservationIgnored public var onImport: (@MainActor () -> Void)?

    /// Force a campaign/quest detection pass (S&D's `do_cp_info`). Wired by
    /// the app to the session; lets the player detect an already-running
    /// campaign that wasn't auto-detected on the grant line.
    @ObservationIgnored public var onScan: (@MainActor () -> Void)?

    /// Request the "empty this world's SnDdb.db" flow (development/testing).
    /// Wired by the app; `nil` makes it inert.
    @ObservationIgnored public var onReset: (@MainActor () -> Void)?

    /// Request installing the (separately-downloaded) Search-and-Destroy plugin.
    /// Wired by the app; `nil` hides the install affordance.
    @ObservationIgnored public var onInstall: (@MainActor () -> Void)?

    /// Whether S&D is installed. Set by the app (reads
    /// ``MudCore/SearchAndDestroyAssets/isInstalled``) so the panel can offer
    /// the install flow when it's absent.
    public var isInstalled = true
    /// True while a download/install is in flight (drives the panel's spinner).
    public var isInstalling = false
    /// The most recent install error, surfaced in the panel; cleared on retry.
    public var installError: String?
    /// S&D area keys (from its `area` table) for `runto`/`xrt` argument
    /// completion (#32 A). Loaded once when S&D is installed; static thereafter.
    @ObservationIgnored public var areaKeys: [String] = []

    /// A global quest the game says you can join (D-144), the oldest when
    /// there are several. Set by the iOS app from the session; S&D itself
    /// doesn't track quests you haven't joined.
    public var joinableGlobalQuest: JoinableGlobalQuest?

    /// The S&D icon's badge: "C" a campaign can be taken, "Q" a quest, "G" a
    /// global quest to join; any together ("C Q G"). `nil` when none.
    public var badgeLetters: String? {
        var letters = model?.readyLetters.map { [$0] } ?? []
        if joinableGlobalQuest != nil { letters.append("G") }
        return letters.isEmpty ? nil : letters.joined(separator: " ")
    }

    /// The badge read aloud.
    public var badgeDescription: String? {
        let parts = [
            model?.campaignIsReady == true ? "Campaign ready" : nil,
            model?.canRequestQuest == true ? "Quest ready" : nil,
            joinableGlobalQuest.map { "Global quest \($0.number) open to join" }
        ].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    public init(model: SearchAndDestroyModel? = nil) {
        self.model = model
    }

    /// Replace the model from a published JSON snapshot.
    public func update(json: String) {
        if let decoded = SearchAndDestroyModel.decode(json) { model = decoded }
    }

    /// Replace the model directly (e.g. previews/tests).
    public func update(_ model: SearchAndDestroyModel?) {
        self.model = model
    }

    /// Whether the panel's controls should act (a command handler is wired).
    public var isInteractive: Bool {
        onCommand != nil
    }

    /// Dispatch an S&D command, if a handler is wired.
    public func run(_ command: String) {
        onCommand?(command)
    }

    /// Click a target row: re-target it via S&D's `xcp <index>` (the same path
    /// the original miniwindow's clickable target link used).
    public func selectTarget(_ index: Int) {
        run("xcp \(index)")
    }

    /// Trigger the SnDdb.db import flow, if wired.
    public func requestImport() {
        onImport?()
    }

    /// Force a campaign/quest detection pass, if wired.
    public func scan() {
        onScan?()
    }

    /// Trigger the SnDdb.db reset flow (development/testing), if wired.
    public func requestReset() {
        onReset?()
    }

    /// Trigger the S&D download/install flow, if wired.
    public func requestInstall() {
        onInstall?()
    }
}
