import Foundation
@testable import MudCore
import Testing

/// Spells in the state model (S0b item 5, #84;
/// `docs/plans/S0B_ITEM5_PROPOSAL.md`): the book and affects from
/// `{spellheaders}`, recoveries from `{recoveries}`, kept current by the
/// spellup tags. Lines are copied from the recordings named on each test;
/// lists are shortened to the rows each test needs.
@Suite("Spells")
struct SpellsTests {
    /// `session-20260925-060200`'s `slist hsp` at 06:02:02, shortened.
    private let fullList = [
        "{spellheaders hsp}",
        "3,acid blast,1,0,0,-1,1",
        "317,absorb,2,1095,100,-1,1",
        "258,accelerate,3,521,100,-1,1",
        "547,ambush,0,0,0,5,2",
        "{/spellheaders}"
    ]
    private let recoveryList = [
        "{recoveries hsp}", "0,Augmentation,0", "50,Quickstab,268", "{/recoveries}"
    ]

    private func line(_ text: String, at seconds: TimeInterval) -> Line {
        Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: seconds), text: text)
    }

    @discardableResult
    private func feed(
        _ tracker: inout ActionableStateTracker,
        _ lines: [String],
        at seconds: TimeInterval = 0
    ) -> ActionableStateTracker.Change {
        var change = ActionableStateTracker.Change()
        for text in lines {
            change.merge(tracker.ingest(line(text, at: seconds)))
        }
        return change
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    @Test("nothing seen is unknown, not empty")
    func unknown() {
        let spells = ActionableStateTracker().state.spells
        #expect(spells.book == nil && spells.affects == nil && spells.recoveries == nil)
        #expect(spells.failures.isEmpty)
    }

    @Test("a full list replaces the book and the affects; {recoveries} the recoveries")
    func fullListAndRecoveries() {
        var tracker = ActionableStateTracker()
        let change = feed(&tracker, fullList + recoveryList, at: 100)
        #expect(change.entities == [.spells] && change.state)
        let spells = tracker.state.spells
        #expect(spells.book?.coverage == .full && spells.book?.spells.count == 4)
        #expect(spells.book?.listedAt == date(100) && spells.book?.lists == 1)
        #expect(spells.affects?.endsAt == [317: date(1195), 258: date(621)])
        #expect(spells.affects?.isComplete == true)
        #expect(spells.recoveries?.endsAt == [50: date(368)])
        #expect(spells.recoveryNames == [0: "Augmentation", 50: "Quickstab"])
        #expect(spells.spellups.map(\.name) == ["absorb"])
        #expect(spells.attacks.isEmpty, "acid blast is unpracticed")
        #expect(tracker.state.status(of: .recoveries).blocks == 1)
    }

    /// `session-20261201-133033`, 19:28:59: a learned list never holds a 0%
    /// row, so a spell it leaves out is unpracticed.
    @Test("a learned list after a full one updates its rows and unpractices the rest (Q4)")
    func learnedAfterFull() {
        var tracker = ActionableStateTracker()
        feed(&tracker, fullList, at: 100)
        feed(&tracker, ["{affon}999,60"], at: 110) // an affect no learned list can speak for
        let learned = [
            "{spellheaders learned}", "317,absorb,2,267,100,-1,1", "3,acid blast,1,0,95,-1,1",
            "{/spellheaders}"
        ]
        feed(&tracker, learned, at: 200)
        let spells = tracker.state.spells
        #expect(spells.book?.coverage == .full && spells.book?.lists == 2)
        #expect(spells.spell(3)?.practiced == 95)
        #expect(spells.spell(258)?.practiced == 0, "left out of a learned list")
        #expect(spells.affects?.endsAt == [317: date(467), 258: date(621), 999: date(170)])
        #expect(spells.attacks.map(\.name) == ["acid blast"])
    }

    @Test("a learned list before any full one is the book, learned only")
    func learnedOnly() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{spellheaders learned}", "317,absorb,2,267,100,-1,1", "{/spellheaders}"], at: 5)
        let spells = tracker.state.spells
        #expect(spells.book?.coverage == .learned && spells.book?.spells.count == 1)
        #expect(spells.affects?.isComplete == false, "a learned list can't speak for unlearned spells")
    }

    /// `session-20260925-060200`, 06:06:30: Quickstab's recovery ends and
    /// starts again.
    @Test("the tags start and end affects and recoveries")
    func tags() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{affon}317,1095", "{recon}50,327"], at: 10)
        #expect(tracker.state.spells.affects?.endsAt == [317: date(1105)])
        #expect(tracker.state.spells.affects?.isComplete == false)
        #expect(tracker.state.spells.recoveries?.endsAt == [50: date(337)])
        #expect(feed(&tracker, ["{affoff}317"], at: 20).entities == [.spells])
        #expect(feed(&tracker, ["{affoff}317"], at: 21).entities.isEmpty, "nothing held to end")
        feed(&tracker, ["{recoff}50"], at: 30)
        #expect(tracker.state.spells.affects?.endsAt.isEmpty == true)
        #expect(tracker.state.spells.recoveries?.endsAt.isEmpty == true)
        #expect(tracker.state.status(of: .affoff).arrivals == 2)
    }

    /// `session-20260925-060200`, 06:08:53: invis is already on you.
    @Test("{sfail} keeps each spell's last failure (Q3)")
    func failures() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{sfail}58,0,2,-1"], at: 1)
        feed(&tracker, ["{sfail}58,1,3,50"], at: 2)
        let failure = tracker.state.spells.failures[58]
        #expect(failure == CastFailure(reason: .blockedByRecovery, atOther: true, recovery: 50, at: date(2)))
        #expect(feed(&tracker, ["{sfail}58,2,2,-1"], at: 3).entities.isEmpty, "target is 0 or 1")
    }

    /// `session-20260925-060200`, 06:30:22.
    @Test("{skillgain} moves a known row's practiced percentage (Q2)")
    func skillgain() {
        var tracker = ActionableStateTracker()
        #expect(feed(&tracker, ["{skillgain}33,100"]).entities.isEmpty, "no book yet")
        feed(&tracker, ["{spellheaders hsp}", "33,detect hidden,3,1693,99,-1,1", "{/spellheaders}"])
        #expect(feed(&tracker, ["{skillgain}33,100"]).entities == [.spells])
        #expect(tracker.state.spells.spell(33)?.practiced == 100)
    }

    /// `session-20260822-141044`, 14:27:37: `help slist`'s example block.
    @Test("a block with a line that isn't a row is not a list")
    func helpText() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{recoveries}", "0,Augmentation,0", "...", "18,Shielding Timeout,0", "{/recoveries}"])
        #expect(tracker.state.spells.recoveries == nil)
        #expect(tracker.state.status(of: .recoveries).blocks == 1, "still a block")
        feed(&tracker, ["{spellheaders}", "317,absorb,2,267,100,-1,1", "Syntax: slist", "{/spellheaders}"])
        #expect(tracker.state.spells.book == nil)
    }

    @Test("affected and recoveries lists are not read (no recording has either)")
    func otherFilters() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{spellheaders affected}", "317,absorb,2,267,100,-1,1", "{/spellheaders}"])
        #expect(tracker.state.spells.book == nil && tracker.state.spells.affects == nil)
    }

    @Test("spells reach plugins at once and the UI at most once a second (Q5)")
    func liveRefresh() {
        var tracker = ActionableStateTracker()
        #expect(tracker.ingest(line("{affon}1,60", at: 0)).state) // first sighting
        let soon = tracker.ingest(line("{affon}2,60", at: 0.3))
        #expect(soon.entities == [.spells] && !soon.state)
        #expect(tracker.ingest(line("{affon}3,60", at: 1.2)).state)
    }

    @Test("a fresh connection forgets spells")
    func reset() {
        var tracker = ActionableStateTracker()
        feed(&tracker, fullList + recoveryList + ["{sfail}58,0,2,-1"])
        tracker.reset()
        #expect(tracker.state.spells == Spells())
    }
}
