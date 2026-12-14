/// The iOS movement pad's keys and what the room says about each (D-137,
/// I4 #98): a compass cross with up and down, read from S0b's ``RoomExits``.
///
/// Pure, so what the pad shows is tested without UIKit. Aardwolf has no
/// diagonal movement, so the pad has none.
public enum MovementPad {
    public enum Direction: String, CaseIterable, Sendable {
        case north, east, south, west, up, down

        /// What a tap sends.
        public var command: String {
            rawValue
        }

        /// What dragging off the key sends: open the door that way.
        public var openCommand: String {
            "open \(rawValue)"
        }

        /// The key's label.
        public var letter: String {
            String(rawValue.prefix(1)).uppercased()
        }
    }

    /// What a key shows. Every key stays tappable: the game answers, and the
    /// state can lag a moment behind a move.
    public enum KeyState: Sendable, Equatable {
        /// No room known yet (before login, or an unmappable room before its
        /// `{exits}` line): shown as normal.
        case unknown
        /// The room has an exit that way.
        case open
        /// The room has an exit that way behind a closed door.
        case closedDoor
        /// The room has no exit that way: dimmed.
        case absent
    }

    /// Each direction's state in a room with `exits` (`nil`: not known).
    public static func states(for exits: RoomExits?) -> [Direction: KeyState] {
        var states: [Direction: KeyState] = [:]
        for direction in Direction.allCases {
            guard let exits else {
                states[direction] = .unknown
                continue
            }
            let exit = exits.exits.first { !$0.isCustom && $0.command == direction.command }
            switch exit?.closed {
            case .some(true): states[direction] = .closedDoor
            case .some(false), .none where exit != nil: states[direction] = .open
            default: states[direction] = .absent
            }
        }
        return states
    }
}
