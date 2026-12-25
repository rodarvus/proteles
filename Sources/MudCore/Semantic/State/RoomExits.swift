import Foundation

/// The exits of the room you're in (S0b item 3, #84;
/// `docs/plans/S0B_ITEM3_PROPOSAL.md`), each with the command that takes it
/// (its handle) and what each source says about it:
///
/// - `room.info` lists the compass exits and where they lead, a closed door
///   as an ordinary exit. It lists none in an unmappable room (`num` -1).
/// - The `{exits}` line, the room's own `look`, marks a closed door
///   `(east)`, lists the exits of an unmappable room, and shows `other` for
///   a custom exit, which it never names.
/// - The Mapper's custom exits: the commands the player has mapped.
public struct RoomExits: Sendable, Equatable {
    public struct Exit: Sendable, Equatable {
        public enum Destination: Sendable, Equatable {
            /// `room.info`'s room number.
            case room(Int)
            /// `room.info`'s -1: a maze exit, either stable but impossible to
            /// map, or reshuffled when the area resets.
            case maze
            /// The Mapper's room uid, for a custom exit.
            case mapped(String)
            /// Listed only by `{exits}`, which gives no destination.
            case unknown
        }

        /// Which source listed an exit.
        public struct Sources: OptionSet, Sendable, Hashable {
            public let rawValue: UInt8
            public init(rawValue: UInt8) {
                self.rawValue = rawValue
            }

            public static let roomInfo = Sources(rawValue: 1)
            public static let exitsLine = Sources(rawValue: 2)
            public static let mapper = Sources(rawValue: 4)
        }

        /// The command that takes it: `north`, or a custom command.
        public let command: String
        public let isCustom: Bool
        public let destination: Destination
        /// Whether the door is closed, by the room's last `{exits}` line;
        /// `nil` without one. Custom exits are never marked.
        public let closed: Bool?
        public let listedBy: Sources
        /// The name of the room a custom exit leads to, when it's mapped.
        public var destinationName: String?
    }

    /// The room these are the exits of (`room.info`'s `num`).
    public let room: Int
    /// Compass exits in the game's order, then custom exits by command.
    public let exits: [Exit]
    /// The room's `{exits}` line showed `other`: a custom exit exists, mapped
    /// or not. `nil` without a line for this room.
    public let otherShown: Bool?
    /// Whether the Mapper's custom exits for this room are known.
    public let mapperAnswered: Bool

    /// A custom exit the game shows (`other`) that the Mapper doesn't have.
    public var hasUnmappedCustomExit: Bool {
        otherShown == true && mapperAnswered && !exits.contains(where: \.isCustom)
    }
}

/// Your vitals (S0b item 3): `char.vitals`, with `char.maxstats`' maxima when
/// they have arrived.
public struct Vitals: Sendable, Equatable {
    public let current: CharVitals
    public let max: CharMaxStats?
}

/// Whether you're fighting, and what (S0b item 3): `char.status`, named. It
/// has no targeting handle: the enemy's name isn't a keyword.
public struct Combat: Sendable, Equatable {
    /// `char.status.state` (`docs/AARDWOLF_DATA_FEEDS.md` §5).
    public let state: Int?
    /// The enemy's name, colour codes stripped; `nil` out of combat.
    public let enemy: String?
    public let enemyPercent: Int?

    /// An enemy is named: state 8, or asleep mid-fight (state 9, when a
    /// mob's spell puts you to sleep, as in `session-20261010-065250`
    /// 20:40:02). Over 579 recorded sessions the game named an enemy in every
    /// state-8 packet, in four state-9 packets, and in no other.
    public var fighting: Bool {
        enemy != nil
    }

    init(_ status: CharStatus) {
        state = status.state
        let target = status.combatTarget
        enemy = target?.name
        enemyPercent = target?.percent
    }

    /// The state's meaning, from Aardwolf's GMCP wiki.
    public static func stateName(_ state: Int) -> String {
        stateNames[state] ?? "unknown (\(state))"
    }

    private static let stateNames = [
        1: "login screen", 2: "login sequence", 3: "active", 4: "AFK", 5: "in a note",
        6: "building", 7: "at a paged-output prompt", 8: "in combat", 9: "sleeping",
        11: "resting or sitting", 12: "running"
    ]
}
