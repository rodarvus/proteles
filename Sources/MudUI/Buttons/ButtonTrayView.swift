#if os(iOS)
    import MudCore
    import SwiftUI

    /// The action group (I4, #98; D-137, D-139): the world's buttons in a
    /// right-aligned column above the movement pad, one ``ButtonGroup`` per
    /// page, and the room's custom exits in a row under it (#115). It floats
    /// over the output wherever the player placed it (its container positions
    /// it); its controls are translucent, so the output shows through them
    /// (#116; dark styling, since the output is dark).
    ///
    /// A horizontal swipe on a button turns the page; the dots show where
    /// you are. A tap fires a button through the session, as on the Mac; a
    /// press dragged off a button that has a flip sends its second command; a
    /// long press opens the editor.
    public struct ButtonTrayView: View {
        private let scripts: ScriptsModel
        /// The room state, for the pad's exits. Read in this body, so a state
        /// snapshot re-renders the tray, not the whole session screen.
        private let state: ActionableStateModel
        /// Sends a pad command as if typed (aliases and the mapper apply).
        private let onPadCommand: (String) -> Void
        /// Takes a custom exit, by the Mapper's command for it.
        private let onCustomExit: (String) -> Void
        /// Asks the game to name the custom exits the map doesn't have.
        private let onNameExits: () async -> [NamedCustomExit]
        /// A button's `replaceInput` action: put text in the command line.
        private let onReplaceInput: (String) -> Void
        /// The side the group is anchored to: its buttons and pad align to
        /// it, so they sit by the screen's edge wherever the player put them.
        private let edge: HorizontalEdge
        /// The tallest the button column may be here: less than
        /// ``columnMaxHeight`` in a small window, so the column scrolls and
        /// the pad stays (a Stage Manager window, I5).
        private let maxColumnHeight: CGFloat
        /// Whether the custom exits sit beside the pad instead of under it.
        private let exitsBesidePad: Bool
        @State private var page = 0
        /// The buttons' own height, so the column takes no more than it needs.
        @State private var buttonsHeight: CGFloat = 0

        /// The pad with the custom-exit row under it, or beside it. The row's
        /// slot is always there, so the pad stays put from room to room.
        public static func padSize(exitsBeside: Bool) -> CGSize {
            let pad = MovementPadView.size
            return exitsBeside
                ? CGSize(width: pad.width * 2 + rowGap, height: pad.height)
                : CGSize(width: pad.width, height: pad.height + rowGap + CustomExitRowView.height)
        }

        /// The space under the button column the pad and its row take, with
        /// the gap above them.
        public static func padAndGapHeight(exitsBeside: Bool) -> CGFloat {
            padSize(exitsBeside: exitsBeside).height + 8
        }

        /// Whether the custom exits go beside the pad here: where the row
        /// under it would leave no room for one button and the page dots (an
        /// iPhone on its side), and there's width for both.
        public static func exitsFitBeside(in area: CGSize) -> Bool {
            area.height < padAndGapHeight(exitsBeside: false) + cellHeight + dotsHeight
                && area.width >= padSize(exitsBeside: true).width * 1.5
        }

        /// Where the pad and its row sit inside the group's frame: its bottom
        /// corner on the group's `edge`, under the button column. Peek cards
        /// keep clear of it.
        public static func padFrame(
            in group: CGRect, edge: HorizontalEdge, exitsBeside: Bool
        ) -> CGRect {
            let size = padSize(exitsBeside: exitsBeside)
            return CGRect(
                x: edge == .leading ? group.minX : group.maxX - size.width,
                y: group.maxY - size.height,
                width: size.width,
                height: size.height
            )
        }

        static let cellHeight: CGFloat = 44
        /// The page dots under the column, with their spacing.
        public static let dotsHeight: CGFloat = 24
        static let spacing: CGFloat = 6
        /// Between the pad and the custom-exit row.
        static let rowGap: CGFloat = 6
        /// The tallest the button column grows before it scrolls.
        static let columnMaxHeight: CGFloat = 420
        /// How opaque the tray's controls are over the output.
        static let fillOpacity: Double = 0.5

        public init(
            scripts: ScriptsModel,
            state: ActionableStateModel,
            edge: HorizontalEdge = .trailing,
            maxColumnHeight: CGFloat = .infinity,
            exitsBesidePad: Bool = false,
            onPadCommand: @escaping (String) -> Void,
            onCustomExit: @escaping (String) -> Void,
            onNameExits: @escaping () async -> [NamedCustomExit],
            onReplaceInput: @escaping (String) -> Void
        ) {
            self.scripts = scripts
            self.state = state
            self.edge = edge
            self.maxColumnHeight = maxColumnHeight
            self.exitsBesidePad = exitsBesidePad
            self.onPadCommand = onPadCommand
            self.onCustomExit = onCustomExit
            self.onNameExits = onNameExits
            self.onReplaceInput = onReplaceInput
        }

        public var body: some View {
            VStack(alignment: alignment, spacing: 8) {
                actionColumn
                padAndExits
            }
            // Over the always-dark output, so the controls draw as dark mode
            // whatever the system appearance (the editor sheet keeps it).
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Buttons")
            .accessibilityIdentifier("button-tray")
        }

        @ViewBuilder private var padAndExits: some View {
            let exits = state.state.exits
            let pad = MovementPadView(keys: MovementPad.keys(for: exits), send: onPadCommand)
            let row = CustomExitRowView(
                row: MovementPad.customExitRow(for: exits),
                room: exits?.room,
                onTake: onCustomExit,
                onAsk: onNameExits,
                onMap: { onPadCommand("mapper cexit \($0.command)") },
                onMapByHand: { onReplaceInput("mapper cexit ") }
            )
            if exitsBesidePad {
                // The pad stays at the screen's edge, under the thumb.
                HStack(alignment: .bottom, spacing: Self.rowGap) {
                    if edge == .leading { pad }
                    row
                    if edge == .trailing { pad }
                }
            } else {
                VStack(spacing: Self.rowGap) {
                    pad
                    row
                }
            }
        }

        private var alignment: HorizontalAlignment {
            edge == .leading ? .leading : .trailing
        }

        /// The current page's buttons stacked above the pad, aligned to the
        /// group's edge, then the page dots. The column is as tall as its
        /// buttons, and scrolls past ``columnMaxHeight``.
        private var actionColumn: some View {
            VStack(alignment: alignment, spacing: 2) {
                ScrollView(.vertical) { buttons }
                    .defaultScrollAnchor(.bottom)
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height
                    } action: { _, height in
                        buttonsHeight = height
                    }
                    .frame(height: max(0, min(buttonsHeight, Self.columnMaxHeight, maxColumnHeight)))
                if groups.count > 1 { dots }
            }
            .fixedSize(horizontal: true, vertical: false)
        }

        @ViewBuilder private var buttons: some View {
            if let group = currentGroup {
                VStack(alignment: alignment, spacing: Self.spacing) {
                    ForEach(group.buttons) { button in
                        TrayButtonCell(
                            button: button,
                            isOn: scripts.buttonToggleStates[button.id] ?? false,
                            onFire: { fire(button, flip: false) },
                            onFlip: { fire(button, flip: true) },
                            onSwipe: swiped
                        )
                    }
                }
            }
        }

        private var groups: [ButtonGroup] {
            scripts.buttonBar.groups
        }

        private var currentGroup: ButtonGroup? {
            groups.isEmpty ? nil : groups[min(page, groups.count - 1)]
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

    /// One tray button: tap fires; a press dragged off it sends its flip (when
    /// it has one), showing the flip's label while off; a horizontal swipe
    /// that starts on a button without a flip turns the page. Buttons are
    /// edited in ⋯ › Scripts › Buttons, not here (D-143).
    struct TrayButtonCell: View {
        let button: CommandButton
        let isOn: Bool
        let onFire: () -> Void
        let onFlip: () -> Void
        let onSwipe: (CGFloat) -> Void

        /// While a finger is down on the button (resets itself if the touch
        /// is cancelled, e.g. by the editor sheet opening).
        @GestureState private var pressed = false
        /// While a finger that started on a button with a flip is off it.
        @GestureState private var flipping = false
        @State private var size: CGSize = .zero
        @State private var fired = 0

        /// How far outside the button a finger may stray and still count as on it.
        private static let slop: CGFloat = 12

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
                }
        }

        private var press: some Gesture {
            DragGesture(minimumDistance: 0)
                .updating($pressed) { _, state, _ in state = true }
                .updating($flipping) { drag, state, _ in
                    state = button.flip != nil && !isInside(drag.location)
                }
                .onEnded { drag in
                    if isInside(drag.location) {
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
