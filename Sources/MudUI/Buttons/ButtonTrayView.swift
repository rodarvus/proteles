#if os(iOS)
    import MudCore
    import SwiftUI

    /// The button tray (I4, #98; DESIGN_IOS.md §7.1): the world's buttons as
    /// pages, one ``ButtonGroup`` per page, between the output and the input
    /// bar. A horizontal swipe on the tray turns the page; the dots show where
    /// you are. A tap fires a button through the session, as on the Mac; a
    /// press dragged off a button that has a flip sends its second command;
    /// a long press opens the editor.
    public struct ButtonTrayView: View {
        private let scripts: ScriptsModel
        /// A button's `replaceInput` action: put text in the command line.
        private let onReplaceInput: (String) -> Void
        @State private var page = 0
        @State private var editing: ButtonEditTarget?
        /// The current page's buttons' laid-out height: the tray takes only
        /// that, up to ``visibleRows``, so one row of buttons isn't framed in
        /// two rows' space.
        @State private var contentHeight: CGFloat = 0

        /// Rows the tray shows before a page scrolls inside it.
        private let visibleRows: CGFloat
        static let cellHeight: CGFloat = 44
        static let spacing: CGFloat = 6

        public init(
            scripts: ScriptsModel,
            visibleRows: CGFloat = 2,
            onReplaceInput: @escaping (String) -> Void
        ) {
            self.scripts = scripts
            self.visibleRows = visibleRows
            self.onReplaceInput = onReplaceInput
        }

        public var body: some View {
            VStack(spacing: 4) {
                if let group = currentGroup {
                    grid(group)
                }
                if groups.count > 1 { dots }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.bar)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { swiped($0.translation.width) })
            .sheet(item: $editing) { target in
                ButtonEditorSheet(scripts: scripts, target: target)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Buttons")
            .accessibilityIdentifier("button-tray")
        }

        private var groups: [ButtonGroup] {
            scripts.buttonBar.groups
        }

        private var currentGroup: ButtonGroup? {
            groups.isEmpty ? nil : groups[min(page, groups.count - 1)]
        }

        private func grid(_ group: ButtonGroup) -> some View {
            let rowHeight = Self.cellHeight + Self.spacing
            return ScrollView(.vertical) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 58), spacing: Self.spacing)],
                    spacing: Self.spacing
                ) {
                    ForEach(group.buttons) { button in
                        TrayButtonCell(
                            button: button,
                            isOn: scripts.buttonToggleStates[button.id] ?? false,
                            onFire: { fire(button, flip: false) },
                            onFlip: { fire(button, flip: true) },
                            onEdit: { editing = .button(button.id, group: group.id) },
                            onSwipe: swiped
                        )
                    }
                    addCell(group)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(contentHeight, Self.cellHeight), rowHeight * visibleRows - Self.spacing))
        }

        private func addCell(_ group: ButtonGroup) -> some View {
            Button {
                editing = .new(group: group.id)
            } label: {
                Image(systemName: "plus")
                    .frame(maxWidth: .infinity, minHeight: Self.cellHeight)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a button")
        }

        private var dots: some View {
            HStack(spacing: 2) {
                ForEach(groups.indices, id: \.self) { index in
                    Button {
                        page = index
                    } label: {
                        Circle()
                            .fill(index == min(page, groups.count - 1) ? Color.primary : Color.secondary
                                .opacity(0.4))
                            .frame(width: 7, height: 7)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(groups[index].name)
                    .accessibilityAddTraits(index == page ? .isSelected : [])
                }
            }
        }

        /// A horizontal swipe: left for the next page, right for the previous.
        private func swiped(_ width: CGFloat) {
            guard groups.count > 1, abs(width) > 40 else { return }
            withAnimation(.snappy) {
                page = width < 0 ? min(page + 1, groups.count - 1) : max(page - 1, 0)
            }
        }

        private func fire(_ button: CommandButton, flip: Bool) {
            let action = flip ? button.flip?.action : button.action(
                currentlyOn: scripts.buttonToggleStates[button.id] ?? false
            )
            if case .replaceInput(let text) = action {
                onReplaceInput(text)
                return
            }
            Task {
                if flip {
                    await scripts.fireButtonFlip(button.id)
                } else {
                    await scripts.fireButton(button.id)
                }
            }
        }
    }

    /// What the editor sheet edits: an existing button, or a new one for a
    /// page.
    enum ButtonEditTarget: Identifiable, Hashable {
        case button(UUID, group: UUID)
        case new(group: UUID)

        var id: String {
            switch self {
            case .button(let id, _): "button-\(id)"
            case .new(let group): "new-\(group)"
            }
        }
    }

    /// One tray button: tap fires; a press dragged off it sends its flip (when
    /// it has one), showing the flip's label while off; a long press edits; a
    /// horizontal swipe that starts on a button without a flip turns the page.
    struct TrayButtonCell: View {
        let button: CommandButton
        let isOn: Bool
        let onFire: () -> Void
        let onFlip: () -> Void
        let onEdit: () -> Void
        let onSwipe: (CGFloat) -> Void

        /// While a finger is down on the button (resets itself if the touch
        /// is cancelled, e.g. by the editor sheet opening).
        @GestureState private var pressed = false
        /// While a finger that started on a button with a flip is off it.
        @GestureState private var flipping = false
        /// Where and when the current touch started, to tell a long press
        /// (which opens the editor) from a tap.
        @State private var touchStart: (location: CGPoint, time: Date)?
        @State private var size: CGSize = .zero
        @State private var fired = 0

        /// How far outside the button a finger may stray and still count as on it.
        private static let slop: CGFloat = 12
        /// A hold this long is the editor's long press, not a tap.
        private static let longPress: TimeInterval = 0.5

        var body: some View {
            Text(flipping ? (button.flip?.label ?? button.label) : button.label)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: ButtonTrayView.cellHeight)
                .background(background, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(filled ? .white : .primary)
                .scaleEffect(pressed ? 0.96 : 1)
                .contentShape(Rectangle())
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .gesture(press)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: Self.longPress).onEnded { _ in onEdit() }
                )
                .sensoryFeedback(.impact(weight: .light), trigger: fired)
                .sensoryFeedback(.selection, trigger: flipping)
                .accessibilityElement()
                .accessibilityLabel(button.label)
                .accessibilityHint(hint)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onFire() }
                .accessibilityActions {
                    if let flip = button.flip {
                        Button(flip.label) { onFlip() }
                    }
                    Button("Edit") { onEdit() }
                }
        }

        private var press: some Gesture {
            DragGesture(minimumDistance: 0)
                .updating($pressed) { _, state, _ in state = true }
                .updating($flipping) { drag, state, _ in
                    state = button.flip != nil && !isInside(drag.location)
                }
                .onChanged { drag in
                    if touchStart?.location != drag.startLocation {
                        touchStart = (drag.startLocation, drag.time)
                    }
                }
                .onEnded { drag in
                    let held = touchStart.map { drag.time.timeIntervalSince($0.time) } ?? 0
                    touchStart = nil
                    if isInside(drag.location) {
                        // A long press already opened the editor.
                        guard held < Self.longPress else { return }
                        fired += 1
                        onFire()
                    } else if button.flip != nil {
                        fired += 1
                        onFlip()
                    } else {
                        onSwipe(drag.translation.width)
                    }
                }
        }

        private func isInside(_ point: CGPoint) -> Bool {
            CGRect(origin: .zero, size: size).insetBy(dx: -Self.slop, dy: -Self.slop).contains(point)
        }

        private var hint: String {
            var parts = ["Sends \(Self.describe(button.action))"]
            if let flip = button.flip {
                parts.append("drag off to send \(Self.describe(flip.action))")
            }
            return parts.joined(separator: "; ")
        }

        static func describe(_ action: MacroAction) -> String {
            switch action {
            case .command(let text), .send(let text), .replaceInput(let text): text
            case .script: "a script"
            }
        }

        private var filled: Bool {
            (button.isToggle && isOn) || pressed
        }

        private var background: Color {
            let tint = button.tint.map { Color(hex: $0) } ?? .accentColor
            if flipping { return .orange }
            return filled ? tint.opacity(0.9) : tint.opacity(0.16)
        }
    }
#endif
