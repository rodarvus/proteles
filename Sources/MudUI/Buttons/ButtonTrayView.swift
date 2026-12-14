#if os(iOS)
    import MudCore
    import SwiftUI

    /// The button tray (I4, #98; DESIGN_IOS.md §7.1, D-137): the movement pad
    /// in the bottom-right corner, and the world's buttons in a right-aligned
    /// column above it, one ``ButtonGroup`` per page. The tray floats over the
    /// output's bottom-right corner rather than taking a band of the screen;
    /// its controls are translucent, so the output shows through them (#116;
    /// hardcoded dark styling for now, since the output is always dark).
    ///
    /// A horizontal swipe on a button turns the page; the dots show where
    /// you are. A tap fires a button through the session, as on the Mac; a
    /// press dragged off a button that has a flip sends its second command; a
    /// long press opens the editor.
    public struct ButtonTrayView: View {
        private let scripts: ScriptsModel
        /// The room's exits, for the pad (`nil`: not known).
        private let exits: RoomExits?
        /// Sends a pad command as if typed (aliases and the mapper apply).
        private let onPadCommand: (String) -> Void
        /// A button's `replaceInput` action: put text in the command line.
        private let onReplaceInput: (String) -> Void
        @State private var page = 0
        @State private var editing: ButtonEditTarget?

        static let cellHeight: CGFloat = 44
        static let spacing: CGFloat = 6
        /// The tallest the button column grows before it scrolls.
        static let columnMaxHeight: CGFloat = 420
        /// How opaque the tray's controls are over the output.
        static let fillOpacity: Double = 0.5

        public init(
            scripts: ScriptsModel,
            exits: RoomExits?,
            onPadCommand: @escaping (String) -> Void,
            onReplaceInput: @escaping (String) -> Void
        ) {
            self.scripts = scripts
            self.exits = exits
            self.onPadCommand = onPadCommand
            self.onReplaceInput = onReplaceInput
        }

        public var body: some View {
            VStack(alignment: .trailing, spacing: 8) {
                actionColumn
                MovementPadView(states: MovementPad.states(for: exits), send: onPadCommand)
            }
            .padding(8)
            // Over the always-dark output, so the controls draw as dark mode
            // whatever the system appearance (the editor sheet keeps it).
            .environment(\.colorScheme, .dark)
            .sheet(item: $editing) { target in
                ButtonEditorSheet(scripts: scripts, target: target)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Buttons")
            .accessibilityIdentifier("button-tray")
        }

        /// The current page's buttons stacked right-aligned above the pad,
        /// then the page dots; it scrolls past ``columnMaxHeight``.
        private var actionColumn: some View {
            VStack(alignment: .trailing, spacing: 2) {
                ViewThatFits(in: .vertical) {
                    buttons
                    ScrollView(.vertical) { buttons }
                        .defaultScrollAnchor(.bottom)
                        .scrollIndicators(.hidden)
                }
                if groups.count > 1 { dots }
            }
            .frame(maxHeight: Self.columnMaxHeight, alignment: .bottom)
            .fixedSize(horizontal: true, vertical: false)
        }

        @ViewBuilder private var buttons: some View {
            if let group = currentGroup {
                VStack(alignment: .trailing, spacing: Self.spacing) {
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
            }
        }

        private var groups: [ButtonGroup] {
            scripts.buttonBar.groups
        }

        private var currentGroup: ButtonGroup? {
            groups.isEmpty ? nil : groups[min(page, groups.count - 1)]
        }

        private func addCell(_ group: ButtonGroup) -> some View {
            Button {
                editing = .new(group: group.id)
            } label: {
                Image(systemName: "plus")
                    .frame(width: Self.cellHeight, height: Self.cellHeight)
                    .background(Color.white.opacity(0.15), in: Capsule())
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
            // A pill sized to its label: never shrunk or truncated (D-137).
            Text(flipping ? (button.flip?.label ?? button.label) : button.label)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 14)
                .frame(minWidth: ButtonTrayView.cellHeight, minHeight: ButtonTrayView.cellHeight)
                .background(background, in: Capsule())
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
            return filled ? tint.opacity(0.9) : tint.opacity(ButtonTrayView.fillOpacity)
        }
    }
#endif
