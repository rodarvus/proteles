/// The iOS movement pad's keys and what the room says about each (D-137,
/// I4 #98; D-147): a compass cross with up and down, read from S0b's
/// ``RoomExits``. The room's other custom exits are ``CustomExitKey``s, in a
/// row under the pad (#115).
///
/// Pure, so what the pad shows and sends is tested without UIKit. Aardwolf
/// has no diagonal movement, so the pad has none.
public enum MovementPad {
    public enum Direction: String, CaseIterable, Sendable {
        case north, east, south, west, up, down

        /// The plain direction.
        public var command: String {
            rawValue
        }

        /// The key's label.
        public var letter: String {
            String(rawValue.prefix(1)).uppercased()
        }

        /// The direction a movement command goes in: `west` or `w`.
        init?(movement word: some StringProtocol) {
            let word = word.lowercased()
            guard let match = Self.allCases
                .first(where: { word == $0.rawValue || word == $0.rawValue.prefix(1) })
            else { return nil }
            self = match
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
        /// There's a door that way: a tap opens it, then walks.
        case door
        /// The room has no exit that way: dimmed.
        case absent
    }

    /// One direction's key: what it shows, and what it sends.
    public struct Key: Sendable, Equatable {
        public let state: KeyState
        /// What a tap sends: the direction, or `open west;west` at a door.
        public let command: String
        /// What dragging off the key sends: open the door that way, by the
        /// name the map has for it (`open gate`), without walking.
        public let openCommand: String
    }

    /// Each direction's key in a room with `exits` (`nil`: not known).
    ///
    /// A door is opened on the way through, as the Mapper's walk does it: with
    /// the command the map has for it (`open gate;west`), else `open west;west`.
    /// A door the game shows open gets the plain direction. A door the map has
    /// a command for is a way out even when the game doesn't list it (hidden).
    public static func keys(for exits: RoomExits?) -> [Direction: Key] {
        var openers: [Direction: DoorOpener] = [:]
        for exit in exits?.exits ?? [] where exit.isCustom {
            // The first by command, as the Mapper picks between equals.
            guard let opener = DoorOpener(exit.command), openers[opener.direction] == nil else { continue }
            openers[opener.direction] = opener
        }
        return Dictionary(uniqueKeysWithValues: Direction.allCases.map { direction in
            (direction, key(direction, in: exits, opener: openers[direction]))
        })
    }

    private static func key(_ direction: Direction, in exits: RoomExits?, opener: DoorOpener?) -> Key {
        let open = opener?.openCommand ?? "open \(direction.rawValue)"
        guard let exits else { return Key(state: .unknown, command: direction.command, openCommand: open) }
        let exit = exits.exits.first { !$0.isCustom && $0.command == direction.command }
        let isDoor = switch exit?.closed {
        case .some(let closed): closed
        case .none: opener != nil // hidden, or no `{exits}` line to say
        }
        if isDoor {
            return Key(
                state: .door,
                command: opener?.command ?? "\(open);\(direction.command)",
                openCommand: open
            )
        }
        return Key(state: exit == nil ? .absent : .open, command: direction.command, openCommand: open)
    }

    /// A custom exit that only opens a door and walks through it, as the
    /// Mapper saves one: `open west;west`, `open trapdoor;up`.
    struct DoorOpener: Equatable {
        let direction: Direction
        /// The whole exit, as the map has it.
        let command: String
        /// Its first half: `open trapdoor`.
        let openCommand: String

        init?(_ command: String) {
            let parts = command.split(separator: ";", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].lowercased().hasPrefix("open "),
                  let direction = Direction(movement: parts[1])
            else { return nil }
            self.direction = direction
            self.command = command
            openCommand = parts[0]
        }
    }
}

// MARK: - The custom-exit row

public extension MovementPad {
    /// A custom exit's button in the row under the pad (#115).
    struct CustomExitKey: Sendable, Equatable, Identifiable {
        /// The Mapper's command for it, whole.
        public let command: String
        /// The command itself when it's one short command, else the name of
        /// the room it leads to.
        public let label: String
        /// Where it leads, when the map knows the room's name.
        public let destination: String?

        public var id: String {
            command
        }
    }

    /// The row under the pad.
    enum CustomExitRow: Sendable, Equatable {
        /// The room has no custom exit, as far as anyone knows.
        case empty
        case exits([CustomExitKey])
        /// The game shows a custom exit (`other`) the map doesn't have.
        case unmapped
    }

    /// The longest command shown as itself.
    static let longestCommandLabel = 16

    /// The room's custom exits, but for the door openers, which are on the
    /// direction keys (``keys(for:)``).
    static func customExitRow(for exits: RoomExits?) -> CustomExitRow {
        guard let exits else { return .empty }
        let keys = exits.exits
            .filter { $0.isCustom && DoorOpener($0.command) == nil }
            .map { exit in
                CustomExitKey(
                    command: exit.command,
                    label: label(for: exit),
                    destination: exit.destinationName
                )
            }
        if !keys.isEmpty { return .exits(keys) }
        // Not ``RoomExits/hasUnmappedCustomExit``: a door opener doesn't account
        // for `other`. The Mapper can't add exits from an unmappable room.
        return exits.otherShown == true && exits.mapperAnswered && exits.room != -1 ? .unmapped : .empty
    }

    private static func label(for exit: RoomExits.Exit) -> String {
        if !exit.command.contains(";"), exit.command.count <= longestCommandLabel { return exit.command }
        if let name = exit.destinationName { return name }
        let first = exit.command.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces)
        return first.count == exit.command.count ? first : first + "…"
    }
}
