import Foundation
@testable import MudCore
import Testing

/// Targets in the state model (S0b item 6, #84;
/// `docs/plans/S0B_ITEM6_PROPOSAL.md`): the quest from `comm.quest`, and
/// the campaign or GQ list Search-and-Destroy publishes. Packets are copied
/// from the recordings named on each test.
@Suite("Targets")
struct TargetsTests {
    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    @discardableResult
    private func quest(
        _ tracker: inout ActionableStateTracker,
        _ json: String,
        at seconds: TimeInterval
    ) -> ActionableStateTracker.Change {
        tracker.ingest(gmcpPackage: "comm.quest", json: json, at: date(seconds))
    }

    @Test("nothing seen is unknown, not empty")
    func unknown() {
        let targets = ActionableStateTracker().state.targets
        #expect(targets.quest == nil && targets.list == nil)
    }

    /// `session-20261202-101348`, 10:13:51–10:47:22: a quest from ready to
    /// ready again.
    @Test("a quest from start to completion")
    func lifecycle() throws {
        var tracker = ActionableStateTracker()
        quest(&tracker, #"{ "action": "status", "status": "ready" }"#, at: 0)
        #expect(tracker.state.targets.quest?.phase == .ready)
        let start = quest(
            &tracker,
            #"{ "action": "start", "targ": "a jotun", "room": "Thrivaldi's Cave", "#
                + #""area": "Jotunheim", "timer": 48 }"#,
            at: 194
        )
        #expect(start.entities == [.targets] && start.state)
        var state = try #require(tracker.state.targets.quest)
        #expect(state.phase == .hunting && state.isOnQuest)
        let jotun = QuestState.Target(mob: "a jotun", room: "Thrivaldi's Cave", area: "Jotunheim")
        #expect(state.target == jotun)
        #expect(state.endsAt == date(194 + 48 * 60))
        quest(&tracker, #"{ "action": "killed", "time": 48 }"#, at: 202)
        state = try #require(tracker.state.targets.quest)
        #expect(state.phase == .killed && state.target?.mob == "a jotun")
        quest(&tracker, #"{ "action": "comp", "qp": 22, "totqp": 64, "wait": 30 }"#, at: 215)
        state = try #require(tracker.state.targets.quest)
        #expect(state.phase == .waiting && state.target == nil && !state.isOnQuest)
        #expect(state.availableAt == date(215 + 30 * 60) && state.endsAt == nil)
        quest(&tracker, #"{ "action": "ready" }"#, at: 2011)
        #expect(tracker.state.targets.quest?.phase == .ready)
        #expect(tracker.state.status(of: .commQuest).arrivals == 5)
    }

    @Test("status answers: waiting, on a quest, target missing, target killed")
    func status() {
        var tracker = ActionableStateTracker()
        quest(&tracker, #"{ "action": "status", "wait": 12 }"#, at: 0)
        #expect(tracker.state.targets.quest?.phase == .waiting)
        #expect(tracker.state.targets.quest?.availableAt == date(720))
        // `session-20261001-070310`: one of the 62 status packets that name
        // the open quest (room and area shortened).
        let badger = #"{ "action": "status", "targ": "a syrup badger", "#
            + #""room": "R", "area": "A", "timer": 41 }"#
        quest(&tracker, badger, at: 1)
        #expect(tracker.state.targets.quest?.phase == .hunting)
        #expect(tracker.state.targets.quest?.target?.mob == "a syrup badger")
        // `session-20260912-155515`, 16:35:23: the target can't be found;
        // keep who it was.
        let missing = #"{ "action": "status", "targ": "missing", "room": "", "area": "", "timer": 41 }"#
        quest(&tracker, missing, at: 2)
        #expect(tracker.state.targets.quest?.phase == .missing)
        #expect(tracker.state.targets.quest?.target?.mob == "a syrup badger")
        // The reference's `target: killed`; no recording has it.
        quest(&tracker, #"{ "action": "status", "target": "killed", "timer": 40 }"#, at: 60)
        #expect(tracker.state.targets.quest?.phase == .killed)
    }

    @Test("fail, timeout, reset and warning")
    func otherActions() {
        var tracker = ActionableStateTracker()
        let start = #"{ "action": "start", "targ": "a dog", "room": "R", "area": "A", "timer": 30 }"#
        quest(&tracker, start, at: 0)
        quest(&tracker, #"{ "action": "warning", "time": 5 }"#, at: 1500)
        #expect(tracker.state.targets.quest?.endsAt == date(1800))
        #expect(tracker.state.targets.quest?.phase == .hunting)
        quest(&tracker, #"{ "action": "timeout", "wait": "0" }"#, at: 1800) // the reference compares "0"
        #expect(tracker.state.targets.quest?.phase == .ready)
        quest(&tracker, #"{ "action": "fail", "wait": 15 }"#, at: 1900)
        #expect(tracker.state.targets.quest?.phase == .waiting)
        // `session-20261024-204523`, 23:00:35: `quest reset` sets the wait
        // to about a minute.
        quest(&tracker, #"{ "action": "reset", "timer": 1 }"#, at: 2000)
        #expect(tracker.state.targets.quest?.availableAt == date(2060))
    }

    @Test("a packet that leaves the quest as it was changes nothing but the count")
    func repeats() {
        var tracker = ActionableStateTracker()
        quest(&tracker, #"{ "action": "status", "status": "ready" }"#, at: 0)
        let again = quest(&tracker, #"{ "action": "status", "status": "ready" }"#, at: 2)
        #expect(again.entities.isEmpty)
        #expect(quest(&tracker, #"{ "action": "newthing" }"#, at: 3).entities.isEmpty)
        #expect(tracker.state.status(of: .commQuest).arrivals == 3)
    }

    private let listJSON = """
    {"activity":"cp","player_on_cp":true,"player_on_gq":false,"target_count":2,"targets":[
      {"index":1,"mob":"a dog","keyword":"dog","area":"wow","location":"War of the Wizards",
       "link_type":"area","current":true},
      {"index":2,"mob":"the gatekeeper","keyword":"gatekeeper","room":"A gate","area":"academy","dead":true}
    ]}
    """

    @Test("S&D's publish is its list, with each target's index and keyword")
    func list() throws {
        var tracker = ActionableStateTracker()
        let change = tracker.ingest(searchAndDestroy: listJSON, at: date(10))
        #expect(change.entities == [.targets] && change.state)
        let list = try #require(tracker.state.targets.list)
        #expect(list.activity == .campaign && list.onCampaign && !list.onGlobalQuest)
        #expect(list.targets.map(\.keyword) == ["dog", "gatekeeper"])
        #expect(list.targets.map(\.index) == [1, 2])
        #expect(list.targets[0].current && list.targets[1].dead)
        #expect(list.publishedAt == date(10))
        #expect(tracker.state.status(of: .searchAndDestroy).arrivals == 1)
    }

    @Test("a publish that repeats the list only moves its time")
    func repeatedList() {
        var tracker = ActionableStateTracker()
        tracker.ingest(searchAndDestroy: listJSON, at: date(10))
        let again = tracker.ingest(searchAndDestroy: listJSON, at: date(20))
        #expect(again.entities.isEmpty)
        #expect(tracker.state.targets.list?.publishedAt == date(20))
        #expect(tracker.state.status(of: .searchAndDestroy).arrivals == 2)
        let ended = tracker.ingest(
            searchAndDestroy: #"{"activity":"none","player_on_cp":true,"targets":{}}"#,
            at: date(30)
        )
        #expect(ended.entities == [.targets], "a GQ ending empties S&D's list while a campaign is on")
        #expect(tracker.state.targets.list?.activity == TargetList.Activity.none)
        #expect(tracker.state.targets.list?.targets.isEmpty == true)
        #expect(tracker.state.targets.list?.onCampaign == true)
    }

    @Test("a publish that isn't S&D's model counts and changes nothing")
    func unreadable() {
        var tracker = ActionableStateTracker()
        #expect(tracker.ingest(searchAndDestroy: "not json", at: date(1)).entities.isEmpty)
        #expect(tracker.state.targets.list == nil)
        #expect(tracker.state.status(of: .searchAndDestroy).isSeen)
    }

    @Test("the feeds: comm.quest is GMCP, S&D's list a plugin publish, neither a tag")
    func feeds() {
        #expect(ActionableState.Feed.commQuest.kind == .gmcp)
        #expect(ActionableState.Feed.searchAndDestroy.kind == .plugin)
        #expect(ActionableState.Feed(marker: "comm.quest") == nil)
        #expect(ActionableState.Feed(marker: "S&D targets") == nil)
    }

    @Test("a fresh connection forgets targets")
    func reset() {
        var tracker = ActionableStateTracker()
        tracker.ingest(searchAndDestroy: listJSON, at: date(1))
        quest(&tracker, #"{ "action": "ready" }"#, at: 1)
        tracker.reset()
        #expect(tracker.state.targets == Targets())
    }
}
