import Foundation
@testable import MudCore
import MudUI
import Testing

/// The State inspector's Targets tab (S0b item 6, #84).
@Suite("StateInspectorTargets")
struct StateInspectorTargetsTests {
    private let utc = TimeZone(identifier: "UTC") ?? .current

    private func time(_ seconds: TimeInterval) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = utc
        return Date(timeIntervalSince1970: seconds).formatted(style)
    }

    @Test("nothing seen reads unknown, and the list says it needs S&D")
    func unknown() {
        let summary = StateInspectorTargets(Targets(), timeZone: utc)
        #expect(summary.quest.map(\.detail) == ["Not seen this connection"])
        #expect(summary.list.first?.detail == "Not published this connection")
        #expect(summary.list.first?.note == "needs Search-and-Destroy")
    }

    @Test("a quest, and S&D's list with index, keyword, place and flags")
    func rows() {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(
            gmcpPackage: "comm.quest",
            json: #"{ "action": "start", "targ": "a jotun", "room": "Thrivaldi's Cave", "#
                + #""area": "Jotunheim", "timer": 48 }"#,
            at: Date(timeIntervalSince1970: 0)
        )
        _ = tracker.ingest(
            searchAndDestroy: #"{"activity":"gq","player_on_cp":true,"player_on_gq":true,"targets":["#
                + #"{"index":1,"mob":"a dog","keyword":"dog","area":"wow","current":true,"dead":true}]}"#,
            at: Date(timeIntervalSince1970: 60)
        )
        let summary = StateInspectorTargets(tracker.state.targets, timeZone: utc)
        #expect(summary.quest.map(\.name) == ["Status", "Target", "Ends"])
        #expect(summary.quest.map(\.detail) == ["Hunting", "a jotun", "at \(time(2880))"])
        #expect(summary.quest[1].note == "Thrivaldi's Cave · Jotunheim")
        #expect(summary.list[0].detail == "Global quest · 1 target")
        #expect(summary.list[0].note == "on: campaign and GQ · published at \(time(60))")
        #expect(summary.list[1].name == "1. a dog")
        #expect(summary.list[1].detail == "'dog'")
        #expect(summary.list[1].note == "wow · hunting · dead")
    }
}
