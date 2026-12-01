import Foundation
@testable import MudCore
@testable import MudUI
import Testing

/// The State inspector's Items section (S0b item 4).
@Suite("StateInspectorItems")
struct StateInspectorItemsTests {
    private func line(_ text: String, at seconds: TimeInterval) -> Line {
        Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: seconds), text: text)
    }

    @Test("nothing seen reads as unknown, not empty")
    func unknown() {
        let summary = StateInspectorItems(Items())
        #expect(summary.rows == [
            .init(name: "Carried", detail: "Not seen this connection", note: nil),
            .init(name: "Worn", detail: "Not seen this connection", note: nil)
        ])
    }

    @Test("lists, partial listings, slots, bags and portals")
    func listed() throws {
        var tracker = ActionableStateTracker()
        for text in [
            "{invdata}", "3629436877,NKGH,a @YBag of @RAardwolf@w,291,11,1,-1,-1", "{/invdata}",
            "{invdata 3629436877}", "3708495220,NKMGH,a @Gring@w,101,20,1,-1,-1", "{/invdata}",
            "{invmon}2,3778234701,-1,7"
        ] {
            _ = tracker.ingest(line(text, at: 66576))
        }
        let utc = try #require(TimeZone(identifier: "UTC"))
        let summary = StateInspectorItems(tracker.state.items, timeZone: utc)
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = utc
        let time = Date(timeIntervalSince1970: 66576).formatted(style)
        #expect(summary.rows == [
            .init(name: "Carried", detail: "1 item · listed at \(time)", note: nil),
            .init(name: "Worn", detail: "1 item · partial", note: nil),
            .init(name: "  back", detail: "3778234701", note: "not named yet"),
            .init(name: "Bag 3629436877", detail: "1 item · listed at \(time)", note: "a Bag of Aardwolf"),
            .init(name: "Portal", detail: "3708495220 · in bag 3629436877", note: "a ring")
        ])
    }
}
