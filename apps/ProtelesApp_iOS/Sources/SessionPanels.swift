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
    /// S&D's large card, with every target (D-144).
    var expanded = false
    var onToggleExpanded: () -> Void = {}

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
        case .searchAndDestroy:
            SearchAndDestroyPeek(
                model: model.snd,
                expanded: expanded,
                measuring: measuring,
                onToggleExpanded: onToggleExpanded
            )
        case .consider:
            scrolling {
                ConsiderPeek(model: model.consider)
            }
        case .map:
            MapPanelView(model: model.appSession.map)
        case .textMap:
            textMap
                // The shared view starts the model when it appears; with no
                // map yet the card shows its own message instead, so start
                // it here, or it would never see the first map.
                .task { await model.appSession.asciiMap.start() }
        }
    }

    @ViewBuilder private var textMap: some View {
        if model.appSession.asciiMap.lines.isEmpty {
            // Its own wrapping message: the shared view's empty state is
            // sized for a Mac window, and ran off a narrow card.
            Text("Aardwolf's map appears here once you're in the game and moving.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(14)
        } else if measuring {
            MapView(model: model.appSession.asciiMap).fixedSize()
        } else {
            // Both ways: a wide map scrolls rather than wrapping its art.
            ScrollView([.vertical, .horizontal]) {
                MapView(model: model.appSession.asciiMap)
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
