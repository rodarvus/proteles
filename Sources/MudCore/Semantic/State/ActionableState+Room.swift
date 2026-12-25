import Foundation

/// What the owners hand the state model with a GMCP packet (S0b item 3,
/// D-129): the store's state after the packet, and, with `room.info`, the
/// Mapper's custom exits for that room (`nil` when there is no mapper).
public struct OwnedState: Sendable {
    public var gmcp: GMCPState
    public var customExits: [RichExits.CustomExit]?

    public init(gmcp: GMCPState, customExits: [RichExits.CustomExit]? = nil) {
        self.gmcp = gmcp
        self.customExits = customExits
    }
}

/// The Mapper's custom exits for one room.
struct MapperExits: Sendable, Equatable {
    let room: Int
    let exits: [RichExits.CustomExit]
}

/// An `{exits}` line and the room it was taken for.
struct BoundExitsLine: Sendable, Equatable {
    let room: Int
    let line: ExitsLine
}

/// What became of the `{exits}` lines this connection (S0b item 3 §2.5).
public struct ExitLineCounts: Sendable, Equatable {
    /// Taken for the room they arrived in.
    public var applied = 0
    /// Not the current room's directions: a room already left, when a run or
    /// a mobprog moved you on before its text arrived.
    public var forAnotherRoom = 0
    /// Not in the tagged shape the parser knows.
    public var unreadable = 0
}

public extension ActionableState {
    /// The room you're in: `room.info`, as `GMCPState` holds it. Its handle
    /// is `num`; -1 is a room the game won't map. `nil` until `room.info`
    /// arrives this connection.
    var room: RoomInfo? {
        gmcp.room
    }

    /// Your vitals; `nil` until `char.vitals` arrives this connection.
    var vitals: Vitals? {
        gmcp.vitals.map { Vitals(current: $0, max: gmcp.maxStats) }
    }

    /// Whether you're fighting, and what; `nil` until `char.status` arrives.
    var combat: Combat? {
        gmcp.status.map(Combat.init)
    }

    /// The exits of the room you're in, from `room.info`, the room's
    /// `{exits}` line and the Mapper's custom exits. `nil` until `room.info`
    /// arrives, and in a room the game won't map until its `{exits}` line
    /// does: there, `room.info`'s empty exits mean "not told".
    var exits: RoomExits? {
        guard let room = gmcp.room else { return nil }
        let line = exitsLine.flatMap { $0.room == room.num && $0.line.fits(room) ? $0.line : nil }
        if room.num == -1, line == nil { return nil }
        let told = Dictionary((room.exits ?? [:]).map { ($0.key.lowercased(), $0.value) }) { first, _ in
            first
        }
        var exits: [RoomExits.Exit] = []
        for key in ExitsLine.compassOrder {
            let destination = told[key]
            let shown = line?.closed(key)
            guard destination != nil || shown != nil, let word = ExitsLine.compassWord[key] else { continue }
            var sources: RoomExits.Exit.Sources = []
            if destination != nil { sources.insert(.roomInfo) }
            if shown != nil { sources.insert(.exitsLine) }
            exits.append(RoomExits.Exit(
                command: word,
                isCustom: false,
                destination: destination.map { $0 == -1 ? .maze : .room($0) } ?? .unknown,
                closed: shown,
                listedBy: sources
            ))
        }
        let custom = mapperExits.flatMap { $0.room == room.num ? $0.exits : nil }
        for exit in custom ?? [] {
            exits.append(RoomExits.Exit(
                command: exit.command,
                isCustom: true,
                destination: exit.destination.map { .mapped($0) } ?? .unknown,
                closed: nil,
                listedBy: .mapper,
                destinationName: exit.destinationName
            ))
        }
        return RoomExits(room: room.num, exits: exits, otherShown: line?.other, mapperAnswered: custom != nil)
    }
}
