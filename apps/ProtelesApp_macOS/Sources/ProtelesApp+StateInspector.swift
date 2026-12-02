import MudCore
import MudUI
import SwiftUI

/// The State inspector window (S0b item 1, #84): a read-only view of the
/// actionable-state model in tabs, opened from Tools ▸ State Inspector…
/// beside the other developer-facing windows (`docs/plans/S0B_ITEM1_PROPOSAL.md`
/// placed it in Settings ▸ Development; it moved to the Tools menu once its
/// sections outgrew one page).
extension ProtelesApp {
    static let stateInspectorWindowID = "stateInspector"

    var stateInspectorWindow: some Scene {
        Window("State", id: Self.stateInspectorWindowID) {
            StateInspectorView(model: actionableState)
                .frame(minWidth: 460, idealWidth: 560, minHeight: 400, idealHeight: 600)
                .navigationTitle("State")
        }
        .defaultSize(width: 560, height: 600)
    }

    /// A model fed the session's state snapshots for the app's lifetime, so
    /// the window shows the latest state whenever it opens.
    static func followActionableState(session: SessionController) -> ActionableStateModel {
        let model = ActionableStateModel()
        Task { @MainActor in
            await model.run(states: session.actionableStates)
        }
        return model
    }
}
