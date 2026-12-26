import MudAppCore
import MudCore
import MudUI
import SwiftUI

/// The controls over the output (I5, #99; D-139): the action group (buttons
/// and pad) and the peek rail, each where the player placed it, and the open
/// peek's card beside the rail. In arrange mode the groups show handles and
/// move; Done keeps their places, Reset restores the device's defaults.
///
/// Empty space passes touches through to the output.
struct SessionControlsLayer: View {
    let model: ClientModel
    let live: SessionLiveState
    @Binding var layout: SessionLayout
    @Binding var controls: ControlLayout
    @Binding var arranging: Bool
    let device: ControlLayout.Device
    /// The software keyboard is up: a group anchored at the bottom would be
    /// under it, so it hides.
    let keyboardUp: Bool

    @State private var actionSize: CGSize = .zero
    @State private var railSize: CGSize = .zero
    /// The open peek's card at its natural size, when it fits its content.
    @State private var contentSize: CGSize?
    @State private var drag: Drag?

    /// A group being dragged in arrange mode.
    private struct Drag {
        let group: Group
        let snap: ControlPlacement.Snap
    }

    private enum Group: String {
        case actions = "Buttons and pad"
        case rail = "Peek rail"
    }

    /// Space kept between the groups and the output's edges.
    static let inset: CGFloat = 8

    var body: some View {
        GeometryReader { geometry in
            let area = CGRect(origin: .zero, size: geometry.size).insetBy(dx: Self.inset, dy: Self.inset)
            let actionFrame = frame(.actions, size: actionSize, in: area)
            let railFrame = frame(.rail, size: railSize, in: area)
            let exitsBeside = ButtonTrayView.exitsFitBeside(in: area.size)
            let showsActions = shows(.actions, size: actionSize, in: area)
            ZStack(alignment: .topLeading) {
                // The open peek's card, unseen, at its natural size, title bar
                // included (a long title widens it): a card that fits its
                // content takes this size.
                if let panel = layout.openPeek, panel.fitsContent {
                    card(panel, measuring: true)
                        .fixedSize()
                        .hidden()
                        .accessibilityHidden(true)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { contentSize = $0 }
                }
                if arranging {
                    Color.black.opacity(0.35)
                        .contentShape(Rectangle())
                        .accessibilityHidden(true)
                    guides
                }
                placed(.rail, frame: railFrame, visible: shows(.rail, size: railSize, in: area), area: area) {
                    PeekRailView(
                        chat: model.appSession.chat,
                        snd: model.snd,
                        maxHeight: area.height,
                        layout: $layout
                    )
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { railSize = $0 }
                placed(.actions, frame: actionFrame, visible: showsActions, area: area) {
                    ButtonTrayView(
                        scripts: model.appSession.scripts,
                        state: model.appSession.actionableState,
                        edge: actionEdge,
                        maxColumnHeight: area.height - ButtonTrayView.dotsHeight
                            - ButtonTrayView.padAndGapHeight(exitsBeside: exitsBeside),
                        exitsBesidePad: exitsBeside,
                        onPadCommand: { model.send($0) },
                        onCustomExit: { model.takeCustomExit($0) },
                        onNameExits: { await model.session.nameCustomExits() },
                        onReplaceInput: { model.commandLine.recall($0) }
                    )
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { actionSize = $0 }
                // Above the buttons: it never covers the pad, which stays
                // usable, but on a phone it may have to cover some buttons.
                if !arranging, let panel = layout.openPeek, shows(.rail, size: railSize, in: area) {
                    let pad = showsActions ? ButtonTrayView.padFrame(
                        in: actionFrame, edge: actionEdge, exitsBeside: exitsBeside
                    ) : nil
                    let fitting = panel.fitsContent ? contentSize : nil
                    let cardFrame = PeekCardPlacement.frame(
                        beside: railFrame,
                        avoiding: pad,
                        in: area,
                        tall: layout.isTall(panel),
                        fitting: fitting,
                        maxWidth: panel.maxCardWidth,
                        square: panel.hasSquareCard
                    )
                    card(panel)
                        .frame(width: cardFrame.width, height: cardFrame.height)
                        .offset(x: cardFrame.minX, y: cardFrame.minY)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                }
                if arranging {
                    arrangeBar
                        .frame(maxWidth: .infinity)
                        .padding(.top, Self.inset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.snappy(duration: 0.12), value: layout.openPeek)
        }
    }

    // MARK: - Placing the groups

    /// The edge the action group is anchored to, while it's being dragged
    /// too: its contents align to it.
    private var actionEdge: HorizontalEdge {
        controls.actions.corner.isLeading ? .leading : .trailing
    }

    private func placement(_ group: Group) -> ControlPlacement {
        group == .actions ? controls.actions : controls.rail
    }

    /// A group's frame: where it's being dragged to, else its placement.
    private func frame(_ group: Group, size: CGSize, in area: CGRect) -> CGRect {
        if let drag, drag.group == group {
            return CGRect(origin: drag.snap.origin, size: size)
        }
        return placement(group).frame(size: size, in: area)
    }

    /// A group shows unless it doesn't fit, or it's anchored at the bottom
    /// while the keyboard is up (it would be under the keyboard).
    private func shows(_ group: Group, size: CGSize, in area: CGRect) -> Bool {
        if arranging { return true }
        if keyboardUp, placement(group).corner.isBottomAnchored { return false }
        return size.width <= area.width && size.height <= area.height
    }

    private func placed(
        _ group: Group,
        frame: CGRect,
        visible: Bool,
        area: CGRect,
        @ViewBuilder content: () -> some View
    ) -> some View {
        content()
            .fixedSize(horizontal: true, vertical: false)
            .allowsHitTesting(visible && !arranging)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(!visible)
            .modifier(ArrangeElement(group: group.rawValue, arranging: arranging) { corner in
                set(group, to: ControlPlacement(corner: corner))
            })
            .overlay {
                if arranging { handle(group, frame: frame, area: area) }
            }
            .offset(x: frame.minX, y: frame.minY)
    }

    // MARK: - The peek card

    private func card(_ panel: SessionLayout.Panel, measuring: Bool = false) -> some View {
        let isTall = layout.isTall(panel)
        let toggle = { layout.setTall(!isTall, for: panel) }
        // S&D's card fits its content at both sizes: its small card has a
        // "Show all" bar, and its large one a "Less" button up here.
        let isSnD = panel == .searchAndDestroy
        let sndHasTargets = model.snd.model?.targets.isEmpty == false
        return PeekCard(
            title: isSnD ? model.snd.model?.huntTitle ?? panel.title : panel.title,
            isTall: isTall,
            showsSizeToggle: !panel.fitsContent || (isSnD && isTall && sndHasTargets),
            labelsSizeToggle: isSnD,
            titleAccessory: titleAccessory(panel),
            onToggleSize: toggle,
            onClose: { layout.close() },
            content: {
                SessionPanelContent(
                    panel: panel,
                    model: model,
                    live: live,
                    measuring: measuring,
                    expanded: isTall,
                    onToggleExpanded: toggle
                )
            }
        )
    }

    /// The card's own controls in its title bar.
    private func titleAccessory(_ panel: SessionLayout.Panel) -> AnyView? {
        switch panel {
        case .searchAndDestroy where model.snd.isInstalled:
            AnyView(SearchAndDestroyMenu(model: model.snd))
        case .consider:
            AnyView(ConsiderPeekControls(model: model.consider))
        default:
            nil
        }
    }

    // MARK: - Arrange mode

    private func handle(_ group: Group, frame: CGRect, area: CGRect) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Self.arrangeBlue, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .padding(-6)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .global)
                    .onChanged { value in
                        let start = placement(group).frame(size: frame.size, in: area).origin
                        let origin = CGPoint(
                            x: start.x + value.translation.width,
                            y: start.y + value.translation.height
                        )
                        drag = Drag(
                            group: group,
                            snap: ControlPlacement.snap(origin: origin, size: frame.size, in: area)
                        )
                    }
                    .onEnded { _ in
                        guard let drag, drag.group == group else { return }
                        set(group, to: .at(CGRect(origin: drag.snap.origin, size: frame.size), in: area))
                        self.drag = nil
                    }
            )
            .accessibilityHidden(true)
            .overlay(alignment: labelAbove(frame, in: area) ? .top : .bottom) {
                Text(group.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Self.arrangeBlue))
                    .fixedSize()
                    // Outside the outline, clear of the controls: above it,
                    // or below a group at the top, where a label above would
                    // sit under the navigation bar's frosted edge.
                    .offset(y: labelAbove(frame, in: area) ? -24 : 24)
                    // The group itself is VoiceOver's element (ArrangeElement).
                    .accessibilityHidden(true)
            }
    }

    private func labelAbove(_ frame: CGRect, in area: CGRect) -> Bool {
        frame.minY - area.minY > 30
    }

    /// Arrange mode's blue: deeper than the accent, so white text on it
    /// passes the contrast audit.
    private static let arrangeBlue = Color.deepBlue

    private func set(_ group: Group, to placement: ControlPlacement) {
        switch group {
        case .actions: controls.actions = placement
        case .rail: controls.rail = placement
        }
    }

    /// The lines a dragged group snapped to.
    @ViewBuilder private var guides: some View {
        if let snap = drag?.snap {
            if let x = snap.vertical {
                Rectangle().fill(Self.arrangeBlue).frame(width: 1).frame(maxHeight: .infinity)
                    .offset(x: x)
            }
            if let y = snap.horizontal {
                Rectangle().fill(Self.arrangeBlue).frame(height: 1).frame(maxWidth: .infinity)
                    .offset(y: y)
            }
        }
    }

    private var arrangeBar: some View {
        HStack(spacing: 12) {
            Button("Reset") { controls = .defaults(for: device) }
                .buttonStyle(.bordered)
                // White on the dark bar: the accent blue fell just short of
                // the contrast audit.
                .tint(.white)
            Text("Drag to move")
                .font(.subheadline)
                .foregroundStyle(.white)
            Button("Done") { arranging = false }
                .buttonStyle(.borderedProminent)
                .tint(Self.arrangeBlue)
                .accessibilityIdentifier("arrange-done")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color(white: 0.12).opacity(0.95)))
        .environment(\.colorScheme, .dark)
    }
}

extension Color {
    /// Deeper than the accent, so white text on it passes the contrast audit.
    static let deepBlue = Color(red: 0.0, green: 0.33, blue: 0.75)
}

/// While arranging, a group is one element to VoiceOver: its name, and
/// actions that move it to a corner, since dragging is hard by VoiceOver.
private struct ArrangeElement: ViewModifier {
    let group: String
    let arranging: Bool
    let move: (ControlPlacement.Corner) -> Void

    func body(content: Content) -> some View {
        if arranging {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(group)
                .accessibilityHint("Drag to move it, or use the actions to move it to a corner")
                .accessibilityActions {
                    ForEach(ControlPlacement.Corner.allCases, id: \.self) { corner in
                        Button("Move to \(corner.spokenName)") { move(corner) }
                    }
                }
        } else {
            content
        }
    }
}

/// The peek rail with its badges. Its own view, so a new chat line
/// re-renders the rail alone.
private struct PeekRailView: View {
    let chat: ChatModel
    /// S&D's badge: a quest or a campaign can be taken (D-144).
    let snd: SnDPanelModel
    /// The rail scrolls when it's taller than the output.
    let maxHeight: CGFloat
    @Binding var layout: SessionLayout

    var body: some View {
        PeekRail(items: items, open: layout.openPeek?.rawValue, maxHeight: maxHeight) { id in
            guard let panel = SessionLayout.Panel(rawValue: id) else { return }
            layout.toggle(panel)
        }
        // The Channels view starts the chat model when it appears; on iOS
        // it's in a card that may never open, so the rail starts it, or the
        // badge would never count.
        .task { await chat.start() }
        .onChange(of: chat.unseen, initial: true) { markSeenIfOpen() }
        .onChange(of: layout.openPeek) { markSeenIfOpen() }
    }

    private var items: [PeekRail.Item] {
        SessionLayout.Panel.allCases.map { panel in
            switch panel {
            case .channels:
                PeekRail.Item(
                    id: panel.rawValue,
                    title: panel.title,
                    systemImage: panel.systemImage,
                    badge: layout.openPeek != .channels ? chat.unseen : 0
                )
            case .searchAndDestroy:
                PeekRail.Item(
                    id: panel.rawValue,
                    title: panel.title,
                    systemImage: panel.systemImage,
                    badgeText: snd.badgeLetters,
                    badgeDescription: snd.badgeDescription
                )
            default:
                PeekRail.Item(id: panel.rawValue, title: panel.title, systemImage: panel.systemImage)
            }
        }
    }

    private func markSeenIfOpen() {
        if layout.openPeek == .channels, chat.unseen > 0 { chat.markSeen() }
    }
}

private extension SessionLayout.Panel {
    var systemImage: String {
        switch self {
        case .channels: "bubble.left.and.bubble.right"
        case .group: "person.3"
        case .character: "person.text.rectangle"
        case .searchAndDestroy: "scope"
        case .consider: "list.bullet.rectangle"
        case .map: "map"
        case .textMap: "square.grid.3x3"
        }
    }
}

private extension ControlPlacement.Corner {
    var isLeading: Bool {
        self == .topLeading || self == .bottomLeading
    }

    var isBottomAnchored: Bool {
        self == .bottomLeading || self == .bottomTrailing
    }

    var spokenName: String {
        switch self {
        case .topLeading: "top left"
        case .topTrailing: "top right"
        case .bottomLeading: "bottom left"
        case .bottomTrailing: "bottom right"
        }
    }
}
