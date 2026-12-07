import Foundation
@testable import MudCore
import MudUI
import Testing

/// The State inspector's Floor section (S0b item 7, #84).
@Suite("StateInspectorFloor")
struct StateInspectorFloorTests {
    private let utc = TimeZone(identifier: "UTC") ?? .current

    @Test("unknown until {roomobjs}; then count, flags, keyword, source, candidates and sharing")
    func rows() {
        #expect(StateInspectorFloor(nil, timeZone: utc).status == "Not known: no {roomobjs} this connection.")
        #expect(StateInspectorFloor(nil, timeZone: utc).rows.isEmpty)

        var tracker = ActionableStateTracker()
        _ = tracker.ingest(room: 12721, area: "mesolar")
        for text in [
            "{roomobjs}",
            "(M)(G)(H)(N) A bough of the great forest heart lies here.",
            "( 2) (M) The corpse of a minotaur guard is lying here.",
            "A golden key lies here.",
            "A dusty key is hidden here among many items.",
            "{/roomobjs}"
        ] {
            _ = tracker.ingest(Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: 0), text: text))
        }
        _ = tracker.setFloorKeywordOverride(
            "bough",
            for: "A bough of the great forest heart lies here.",
            area: "mesolar"
        )
        let floor = StateInspectorFloor(tracker.state.floorItems, timeZone: utc)
        #expect(floor.status.hasPrefix("4 lines, room 12721 at "))
        #expect(floor.rows.map(\.description) == [
            "(M)(G)(H)(N) A bough of the great forest heart lies here.",
            "(2) (M) The corpse of a minotaur guard is lying here.",
            "A golden key lies here.",
            "A dusty key is hidden here among many items."
        ])
        #expect(floor.rows.map(\.keyword) == ["'bough'", "'corpse'", "'key'", "'key'"])
        #expect(floor.rows[0].detail == "named by you · also: heart, forest, great")
        #expect(floor.rows[1].detail == "corpse")
        #expect(floor.rows[2].detail == "guessed · also: golden · shared with another line")
    }
}
