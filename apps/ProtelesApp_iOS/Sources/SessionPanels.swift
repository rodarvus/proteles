import MudAppCore
import MudCore
import MudUI
import SwiftUI

/// One peek's content (I5, #99; D-139), the same on iPhone and iPad. Each
/// view reads its own model, so an update re-renders that panel alone.
struct SessionPanelContent: View {
    let panel: SessionLayout.Panel
    let model: ClientModel
    let live: SessionLiveState
    /// Laid out at its natural size, with no scroll view, to measure a card
    /// that fits its content (D-139).
    var measuring = false

    var body: some View {
        content
            // The peek card is the panels' dark backdrop, so the Mac panels
            // drop their own fills, as in a floating miniwindow. Their
            // material under grey text failed the contrast audit (I5).
            .environment(\.panelBackgroundOpacity, 0)
    }

    @ViewBuilder private var content: some View {
        switch panel {
        case .channels:
            ChatView(model: model.appSession.chat)
        case .group:
            scrolling {
                GroupPanel(state: live.gmcp, onCommand: { [model] in model.send($0) })
            }
        case .character:
            scrolling {
                InfoPanel(state: live.gmcp)
            }
        }
    }

    @ViewBuilder
    private func scrolling(@ViewBuilder _ content: () -> some View) -> some View {
        if measuring {
            content().fixedSize()
        } else {
            ScrollView { content() }
        }
    }
}
