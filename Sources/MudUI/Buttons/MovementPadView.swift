#if os(iOS)
    import MudCore
    import SwiftUI

    /// The movement pad (D-137, I4 #98): a compass cross with look in the
    /// centre, up in the corner beside north and down in the corner beside
    /// south (the layout players know from other clients), in a fixed place so
    /// the thumb learns where north is. A direction the room has no exit for is
    /// dimmed but still tappable. Tap moves, opening a door on the way: the
    /// door mark says it will (D-147). A press dragged off a key only opens.
    struct MovementPadView: View {
        let keys: [MovementPad.Direction: MovementPad.Key]
        let send: (String) -> Void

        static let key: CGFloat = 52
        static let gap: CGFloat = 4
        /// The cross's height: three keys and two gaps.
        static let height: CGFloat = key * 3 + gap * 2
        /// The pad's size: a three-by-three grid. Peek cards keep clear of
        /// it (D-139).
        static let size = CGSize(width: height, height: height)

        var body: some View {
            Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
                GridRow {
                    Color.clear.frame(width: Self.key, height: Self.key)
                    key(.north)
                    key(.up)
                }
                GridRow {
                    key(.west)
                    lookKey
                    key(.east)
                }
                GridRow {
                    key(.down)
                    key(.south)
                    Color.clear.frame(width: Self.key, height: Self.key)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Movement")
            .accessibilityIdentifier("movement-pad")
        }

        private func key(_ direction: MovementPad.Direction) -> some View {
            PadKey(
                direction: direction,
                key: keys[direction] ?? MovementPad.keys(for: nil)[direction],
                send: send
            )
        }

        private var lookKey: some View {
            Button {
                lookCount += 1
                send("look")
            } label: {
                Image(systemName: "eye")
                    .frame(width: Self.key, height: Self.key)
                    .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: lookCount)
            .accessibilityLabel("Look")
        }

        @State private var lookCount = 0
    }

    /// One direction key: tap moves, through a door if there's one; dragged
    /// off, it shows "open" and only opens the door that way.
    private struct PadKey: View {
        let direction: MovementPad.Direction
        let key: MovementPad.Key?
        let send: (String) -> Void

        @GestureState private var pressed = false
        @GestureState private var opening = false
        @State private var fired = 0
        @State private var size: CGSize = .zero

        /// How far off the key a finger may stray and still count as on it.
        private static let slop: CGFloat = 10

        var body: some View {
            Text(opening ? "open" : direction.letter)
                .font(.system(opening ? .caption : .title3, design: .rounded).weight(.semibold))
                .frame(width: MovementPadView.key, height: MovementPadView.key)
                .foregroundStyle(foreground)
                .background(background, in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    if state == .door, !opening {
                        Image(systemName: "door.left.hand.open")
                            .font(.caption2.weight(.semibold))
                            .padding(4)
                    }
                }
                .scaleEffect(pressed ? 0.94 : 1)
                .contentShape(Rectangle())
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .gesture(press)
                .sensoryFeedback(.impact(weight: .light), trigger: fired)
                .sensoryFeedback(.selection, trigger: opening)
                .accessibilityElement()
                .accessibilityLabel(accessibilityLabel)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(state == .door ? "Opens the door and walks through" : "")
                .accessibilityAction { send(command) }
                .accessibilityActions {
                    Button("Open \(direction.rawValue)") { send(openCommand) }
                }
        }

        private var state: MovementPad.KeyState {
            key?.state ?? .unknown
        }

        private var command: String {
            key?.command ?? direction.command
        }

        private var openCommand: String {
            key?.openCommand ?? "open \(direction.command)"
        }

        private var press: some Gesture {
            DragGesture(minimumDistance: 0)
                .updating($pressed) { _, isPressed, _ in isPressed = true }
                .updating($opening) { drag, isOpening, _ in isOpening = !isInside(drag.location) }
                .onEnded { drag in
                    fired += 1
                    send(isInside(drag.location) ? command : openCommand)
                }
        }

        private func isInside(_ point: CGPoint) -> Bool {
            CGRect(origin: .zero, size: size).insetBy(dx: -Self.slop, dy: -Self.slop).contains(point)
        }

        private var background: Color {
            if opening { return .orange }
            if pressed { return .accentColor.opacity(0.9) }
            if state == .absent { return Color.white.opacity(0.12) }
            return Color.accentColor.opacity(ButtonTrayView.fillOpacity)
        }

        private var foreground: Color {
            if pressed || opening { return .white }
            return state == .absent ? .white.opacity(0.45) : .white
        }

        private var accessibilityLabel: String {
            let name = direction.rawValue.capitalized
            switch state {
            case .unknown, .open: return name
            case .door: return "\(name), door"
            case .absent: return "\(name), no exit"
            }
        }
    }
#endif
