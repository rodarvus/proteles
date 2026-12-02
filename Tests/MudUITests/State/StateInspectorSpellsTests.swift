import Foundation
@testable import MudCore
@testable import MudUI
import Testing

/// The State inspector's Spells section (S0b item 5).
@Suite("StateInspectorSpells")
struct StateInspectorSpellsTests {
    private func line(_ text: String, at seconds: TimeInterval) -> Line {
        Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: seconds), text: text)
    }

    @Test("nothing seen reads as unknown, not empty")
    func unknown() {
        #expect(StateInspectorSpells(Spells()).rows == [
            .init(name: "Book", detail: "Not seen this connection", note: nil),
            .init(name: "Affects", detail: "Not seen this connection", note: nil),
            .init(name: "Recoveries running", detail: "Not seen this connection", note: nil)
        ])
    }

    @Test("the book, affects by end time, running recoveries and failures")
    func listed() throws {
        var tracker = ActionableStateTracker()
        for text in [
            "{spellheaders hsp}", "3,acid blast,1,0,95,-1,1", "317,absorb,2,100,100,-1,1",
            "258,accelerate,3,50,100,-1,1", "547,ambush,0,0,0,5,2", "{/spellheaders}",
            "{recoveries hsp}", "50,Quickstab,268", "{/recoveries}"
        ] {
            _ = tracker.ingest(line(text, at: 0))
        }
        for text in ["{affon}999,10", "{sfail}3,1,4,-1"] {
            _ = tracker.ingest(line(text, at: 5))
        }
        let utc = try #require(TimeZone(identifier: "UTC"))
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = utc
        func time(_ seconds: TimeInterval) -> String {
            Date(timeIntervalSince1970: seconds).formatted(style)
        }
        #expect(StateInspectorSpells(tracker.state.spells, timeZone: utc).rows == [
            .init(name: "Book", detail: "4 skills and spells · 3 learned · listed at \(time(0))", note: nil),
            .init(name: "Affects", detail: "3 affects · listed at \(time(0))", note: nil),
            .init(name: "  spell 999", detail: "until \(time(15))", note: nil),
            .init(name: "  accelerate", detail: "until \(time(50))", note: nil),
            .init(name: "  absorb", detail: "until \(time(100))", note: nil),
            .init(name: "Recoveries running", detail: "1 recovery · listed at \(time(0))", note: nil),
            .init(name: "  Quickstab", detail: "until \(time(268))", note: nil),
            .init(
                name: "Failed: acid blast",
                detail: "not_enough_mana at \(time(5))",
                note: "cast at another"
            )
        ])
    }
}
