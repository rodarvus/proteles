import Foundation
@testable import MudCore
@testable import MudUI
import Testing

/// The State inspector's room, exits, vitals and combat rows (S0b item 3).
@Suite("StateInspectorRoom")
struct StateInspectorRoomTests {
    @Test("nothing seen reads as unknown, not empty")
    func unknown() {
        let summary = StateInspectorRoom(ActionableState())
        #expect(summary.room == "Not seen this connection")
        #expect(summary.exits.isEmpty)
        #expect(summary.exitsFooter.hasPrefix("Unknown until room.info arrives."))
        #expect(summary.vitals == ["Vitals not seen this connection", "Status not seen this connection"])
    }

    @Test("each exit shows its destination, its door and who listed it")
    func exits() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(
            gmcpPackage: "room.info",
            json: #"{ "num": 4509, "name": "Military Square", "zone": "terramire", "#
                + #""exits": { "n": -1, "e": 4508 } }"#
        )
        _ = tracker.ingest(Line(id: LineID(0), text: "{exits}[ Exits: north (east) ]"))
        _ = tracker.ingest(
            gmcpPackage: "char.status",
            json: #"{ "level": 1, "state": 8, "enemy": "a rat", "enemypct": 40 }"#
        )
        let summary = StateInspectorRoom(tracker.state)
        #expect(summary.room == "4509 · Military Square · terramire")
        #expect(summary.exits == [
            .init(command: "north", detail: "maze · open", sources: "room.info, {exits}"),
            .init(command: "east", detail: "→ 4508 · closed", sources: "room.info, {exits}")
        ])
        #expect(summary.exitsFooter.contains("No mapper"))
        #expect(summary.vitals == [
            "Vitals not seen this connection",
            "State 8: in combat",
            "Enemy a rat, 40%"
        ])
    }
}
