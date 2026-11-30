import Foundation
@testable import MudCore
import Testing

/// Room, exits, vitals and combat in the state model (S0b item 3, #84;
/// `docs/plans/S0B_ITEM3_PROPOSAL.md`). The `room.info` and `{exits}` lines
/// are copied from the recordings named on each test.
@Suite("Room, exits, vitals and combat")
struct RoomExitsTests {
    private func line(_ text: String, at seconds: TimeInterval = 0) -> Line {
        Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: seconds), text: text)
    }

    private func room(_ num: Int, exits: String, zone: String = "z") -> String {
        #"{ "num": \#(num), "name": "r", "zone": "\#(zone)", "details": "", "exits": { \#(exits) } }"#
    }

    // MARK: - The {exits} line

    @Test("an exits line reads directions, closed doors, other and none")
    func parse() {
        let line = ExitsLine.parse("{exits}[ Exits: north (east) south up down other ]")
        #expect(line?.directions == ["n": false, "e": true, "s": false, "u": false, "d": false])
        #expect(line?.other == true)
        #expect(ExitsLine.parse("{exits}[ Exits: none ]") == ExitsLine(shown: 0, closed: 0, other: false))
        #expect(ExitsLine.parse("{exits}[ Exits: (northeast) sw ]") == nil)
        #expect(ExitsLine.parse("{exits}[ Exits: (northeast) southwest ]")?.directions == [
            "ne": true,
            "sw": false
        ])
        #expect(ExitsLine.parse("{exits}[ Exits: north portal ]") == nil)
        #expect(ExitsLine.parse("{exits}east") == nil)
    }

    /// session-20261130-075850, 09:17:48: the palace's mobprog sends you on,
    /// so both `room.info` packets come before either room's text, and the
    /// palace's `south` line arrives while the model is in 31407.
    @Test("a line for a room already left is counted, not applied; the room's own line is")
    func transport() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(gmcpPackage: "room.info", json: room(31406, exits: #""s": 31405"#))
        _ = tracker.ingest(gmcpPackage: "room.info", json: room(31407, exits: #""n": 31410, "s": 31408"#))
        let palace = tracker.ingest(line("{exits}[ Exits: south ]"))
        #expect(!palace.entities.contains(.exits))
        #expect(tracker.state.exitLines.forAnotherRoom == 1)
        #expect(tracker.state.exits?.exits.map(\.closed) == [nil, nil])
        let own = tracker.ingest(line("{exits}[ Exits: north south ]"))
        #expect(own.entities == [.exits])
        #expect(tracker.state.exitLines.applied == 1)
        let exits = tracker.state.exits?.exits
        #expect(exits?.map(\.command) == ["north", "south"])
        #expect(exits?.map(\.closed) == [false, false])
        #expect(exits?.first?.destination == .room(31410))
        #expect(exits?.first?.listedBy == [.roomInfo, .exitsLine])
    }

    /// session-20261128-133046, 13:36:07: Military Square's own line, after
    /// 4508's: east is a closed door, which only the line says.
    @Test("a closed door is the line's to say")
    func closedDoor() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(gmcpPackage: "room.info", json: room(
            4509, exits: #""n": 4517, "e": 4508, "s": 4529, "u": 4510, "d": 4533"#
        ))
        _ = tracker.ingest(line("{exits}[ Exits: east (west) ]"))
        _ = tracker.ingest(line("{exits}[ Exits: north (east) south up down ]"))
        let exits = tracker.state.exits?.exits ?? []
        #expect(exits.map(\.command) == ["north", "east", "south", "up", "down"])
        #expect(exits.filter { $0.closed == true }.map(\.command) == ["east"])
        #expect(tracker.state.exitLines == ExitLineCounts(applied: 1, forAnotherRoom: 1, unreadable: 0))
    }

    /// session-20261124-130040, 13:01:17: `room.info` for a room the game
    /// won't map lists no exits; only the line does.
    @Test("an unmappable room's exits are unknown until its line, then the line's")
    func unmappable() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(gmcpPackage: "room.info", json: room(-1, exits: ""))
        #expect(tracker.state.room?.num == -1)
        #expect(tracker.state.exits == nil)
        let change = tracker.ingest(line("{exits}[ Exits: north east south up down ]"))
        #expect(change.entities == [.exits])
        let exits = tracker.state.exits?.exits ?? []
        #expect(exits.map(\.command) == ["north", "east", "south", "up", "down"])
        #expect(exits.allSatisfy { $0.destination == .unknown && $0.listedBy == .exitsLine })
    }

    @Test("a -1 destination is a maze exit, kept")
    func maze() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(gmcpPackage: "room.info", json: room(7, exits: #""n": -1, "s": 6"#))
        #expect(tracker.state.exits?.exits.map(\.destination) == [.maze, .room(6)])
    }

    /// `other` is a custom exit the area's builder made (2026-11-30): the
    /// Mapper's custom exits are the ones the player has mapped.
    @Test("custom exits are the Mapper's; other with none mapped is an unmapped one")
    func customExits() {
        var tracker = ActionableStateTracker()
        var gmcp = GMCPState()
        let json = room(47018, exits: #""n": 47020, "e": 47040, "w": 47041"#)
        gmcp.apply(GMCPMessage(package: "room.info", json: json))
        let mapped = [RichExits.CustomExit(command: "enter portal", destination: "47100")]
        _ = tracker.ingest(
            gmcpPackage: "room.info",
            json: json,
            owned: OwnedState(gmcp: gmcp, customExits: mapped)
        )
        _ = tracker.ingest(line("{exits}[ Exits: north east west other ]"))
        let exits = tracker.state.exits
        #expect(exits?.exits.last == RoomExits.Exit(
            command: "enter portal",
            isCustom: true,
            destination: .mapped("47100"),
            closed: nil,
            listedBy: .mapper
        ))
        #expect(exits?.otherShown == true)
        #expect(exits?.hasUnmappedCustomExit == false)

        _ = tracker.ingest(
            gmcpPackage: "room.info",
            json: json,
            owned: OwnedState(gmcp: gmcp, customExits: [])
        )
        #expect(tracker.state.exits?.hasUnmappedCustomExit == true)
        _ = tracker.ingest(gmcpPackage: "room.info", json: json, owned: OwnedState(gmcp: gmcp))
        #expect(tracker.state.exits?.mapperAnswered == false)
    }

    // MARK: - Reference, don't copy

    /// D-129: the model takes the store's value as given; it doesn't decode
    /// the packet when the owner has handed one in.
    @Test("the owner's value is the model's, whatever the packet's payload")
    func ownedIsTaken() {
        var tracker = ActionableStateTracker()
        var gmcp = GMCPState()
        gmcp.apply(GMCPMessage(package: "char.vitals", json: #"{ "hp": 10, "mana": 20, "moves": 30 }"#))
        let change = tracker.ingest(
            gmcpPackage: "char.vitals",
            json: #"{ "hp": 999, "mana": 999, "moves": 999 }"#,
            owned: OwnedState(gmcp: gmcp)
        )
        #expect(change.entities == [.vitals])
        #expect(tracker.state.vitals?.current == CharVitals(hp: 10, mana: 20, moves: 30))
        #expect(tracker.state.gmcp == gmcp)
    }

    @Test("a payload that doesn't decode leaves the model as it was")
    func malformed() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(gmcpPackage: "char.vitals", json: #"{ "hp": 1, "mana": 2, "moves": 3 }"#)
        let change = tracker.ingest(gmcpPackage: "char.vitals", json: #"{ "hp": 99 }"#)
        #expect(change.entities.isEmpty)
        #expect(tracker.state.vitals?.current.hp == 1)
    }

    // MARK: - Vitals and combat

    @Test("vitals pair with their maxima; combat names the enemy only when fighting")
    func vitalsAndCombat() {
        var tracker = ActionableStateTracker()
        #expect(tracker.state.vitals == nil && tracker.state.combat == nil)
        _ = tracker.ingest(gmcpPackage: "char.vitals", json: #"{ "hp": 1080, "mana": 757, "moves": 374 }"#)
        #expect(tracker.state.vitals?.max == nil)
        let max = tracker.ingest(
            gmcpPackage: "char.maxstats",
            json: #"{ "maxhp": 1297, "maxmana": 811, "maxmoves": 392 }"#
        )
        #expect(max.entities == [.vitals])
        #expect(tracker.state.vitals?.max?.maxhp == 1297)
        _ = tracker.ingest(
            gmcpPackage: "char.status",
            json: #"{ "level": 100, "state": 8, "enemy": "@Ra crossbill@w", "enemypct": 54 }"#
        )
        let combat = tracker.state.combat
        #expect(combat?.fighting == true)
        #expect(combat?.enemy == "a crossbill")
        #expect(combat?.enemyPercent == 54)
        _ = tracker.ingest(gmcpPackage: "char.status", json: #"{ "level": 100, "state": 3, "enemy": "" }"#)
        #expect(tracker.state.combat?.fighting == false)
        #expect(tracker.state.combat?.enemy == nil)
        #expect(Combat.stateName(12) == "running")
        // session-20261010-065250, 20:40:02: "The red mist of doom has put you
        // to sleep!" mid-fight: state 9, the enemy still named.
        _ = tracker.ingest(
            gmcpPackage: "char.status",
            json: #"{ "level": 201, "state": 9, "pos": "Sleeping", "enemy": "a weretiger", "enemypct": 54 }"#
        )
        #expect(tracker.state.combat?.fighting == true)
        #expect(tracker.state.combat?.state == 9)
    }

    @Test("plugins hear every vitals change; the UI at most once a second")
    func liveRefresh() {
        var tracker = ActionableStateTracker()
        func vitals(_ hp: Int, at seconds: TimeInterval) -> ActionableStateTracker.Change {
            tracker.ingest(
                gmcpPackage: "char.vitals",
                json: #"{ "hp": \#(hp), "mana": 1, "moves": 1 }"#,
                at: Date(timeIntervalSince1970: seconds)
            )
        }
        #expect(vitals(10, at: 0).state) // first sighting
        let soon = vitals(9, at: 0.4)
        #expect(soon.entities == [.vitals] && !soon.state)
        let later = vitals(8, at: 1.1)
        #expect(later.entities == [.vitals] && later.state)
        // The pending one publishes with the next packet past the interval,
        // even one that changes nothing.
        #expect(!vitals(7, at: 1.5).state)
        #expect(tracker.ingest(gmcpPackage: "comm.tick", json: "{}", at: Date(timeIntervalSince1970: 2.2))
            .state)
    }
}
