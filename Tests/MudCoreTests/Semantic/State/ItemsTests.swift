import Foundation
@testable import MudCore
import Testing

/// Items in the state model (S0b item 4, #84;
/// `docs/plans/S0B_ITEM4_PROPOSAL.md`): full lists, kept current by
/// `{invmon}` and `{invitem}`. Lines are copied from the recordings named on
/// each test; lists are shortened to the rows each test needs.
@Suite("Items")
struct ItemsTests {
    private let bag = 3_629_436_877
    private let bagRow = "3629436877,NKGH,a @YBag of @RAardwolf@w,291,11,1,-1,-1"
    private let key = "3902842567,KIM,@YKey to Eternity@w,100,13,0,-1,52344"
    private let scroll = "3917868282,K,a scroll of 2*incomplete healing,198,2,0,-1,162801"

    private func line(_ text: String, at seconds: TimeInterval = 0) -> Line {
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

    private func carried(_ tracker: ActionableStateTracker) -> [Int] {
        tracker.state.items.carried?.objectIDs ?? []
    }

    @Test("nothing seen is unknown, not empty")
    func unknown() {
        let items = ActionableStateTracker().state.items
        #expect(items.carried == nil && items.worn == nil && items.bags.isEmpty)
    }

    @Test("a carried list replaces the listing, in the game's order")
    func carriedList() {
        var tracker = ActionableStateTracker()
        let change = feed(&tracker, ["{invdata}", key, bagRow, "{/invdata}"], at: 5)
        #expect(change.entities == [.items] && change.state)
        let listing = tracker.state.items.carried
        #expect(listing?.objectIDs == [3_902_842_567, bag])
        #expect(listing?.isComplete == true && listing?.lists == 1)
        #expect(listing?.listedAt == Date(timeIntervalSince1970: 5))
        #expect(tracker.state.items.containers.map(\.objectID) == [bag])
        #expect(tracker.state.status(of: .invdata).blocks == 1)
    }

    /// `session-20260925-060200`: the 07:38:05 list holds the Key to
    /// Eternity (flags `KIM`); the 07:41:37 list, after `canc`, leaves it out.
    @Test("an invisible item a later list leaves out leaves the model (Q2)")
    func invisibleLeftOut() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", key, bagRow, "{/invdata}"])
        feed(&tracker, ["{invdata}", bagRow, "{/invdata}"])
        #expect(carried(tracker) == [bag])
        #expect(tracker.state.items.item(3_902_842_567) == nil)
        #expect(tracker.state.items.carried?.lists == 2)
    }

    /// `session-20260925-060200`, 06:09:01: the row comes first, then the
    /// item is added.
    @Test("an {invitem} names the item the next {invmon} 4 adds; consumed removes it")
    func addedAndConsumed() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", bagRow, "{/invdata}"])
        let named = feed(&tracker, ["{invitem}3917837331,NMGH,an opal feather,1,23,0,-1,-1"])
        #expect(named.entities.isEmpty, "not yours until it's added")
        let added = feed(&tracker, ["{invmon}4,3917837331,-1,-1"])
        #expect(added.entities == [.items])
        #expect(carried(tracker) == [bag, 3_917_837_331])
        #expect(tracker.state.items.item(3_917_837_331)?.plainName == "an opal feather")
        feed(&tracker, ["{invmon}7,3917837331,-1,-1"])
        #expect(carried(tracker) == [bag])
        #expect(tracker.state.items.rows[3_917_837_331] == nil)
    }

    /// `session-20260925-060200`, 07:38:17: `keep` re-sends the rows with
    /// new flags (`K` → `KM` here).
    @Test("an {invitem} for a located item updates its row in place")
    func inPlace() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", scroll, "{/invdata}"])
        let update = "{invitem}3917868282,KM,a scroll of 2*incomplete healing,198,2,0,-1,163000"
        #expect(feed(&tracker, [update]).entities == [.items])
        #expect(tracker.state.items.item(3_917_868_282)?.flags == "KM")
        #expect(feed(&tracker, [update]).entities.isEmpty, "the same row again changes nothing")
        #expect(carried(tracker) == [3_917_868_282])
    }

    /// `session-20260925-060200`, 07:38:12: the scroll comes off the hold
    /// slot (26) and the dagger goes on as second weapon (25).
    @Test("removed puts a worn item in carried; worn takes it out")
    func removedAndWorn() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invmon}2,3917868282,-1,26"])
        #expect(tracker.state.items.worn?.slots[WearSlot(rawValue: 26)] == 3_917_868_282)
        #expect(tracker.state.items.worn?.isComplete == false)
        #expect(tracker.state.items.carried == nil)
        feed(&tracker, ["{invmon}1,3917868282,-1,26", "{invmon}2,3867645843,-1,25"])
        #expect(tracker.state.items.worn?.slots == [WearSlot(rawValue: 25): 3_867_645_843])
        #expect(carried(tracker) == [3_917_868_282])
        #expect(tracker.state.items.carried?.isComplete == false, "partial: only what {invmon} named")
        #expect(tracker.state.items.locations[3_917_868_282] == .carried)
    }

    /// `session-20261130-121025`: the login's `{invmon}` 2 lines at 12:10:28,
    /// then `eqdata` at 12:11:24 (its fourth name ends in a space).
    @Test("login names worn slots; only eqdata makes worn complete")
    func wornAtLogin() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invmon}2,3644385549,-1,30", "{invmon}2,3778234701,-1,7"])
        #expect(tracker.state.items.worn?.slots.count == 2)
        feed(&tracker, [
            "{eqdata}",
            "3778237244,NKMGH,@x199L@x170o@x117ve@x170 @x199St@x170o@x140ry@w ,91,7,1,3,-1",
            "3708495220,NKMGH,@G(@WShiny@G)@w @ga ring of @wpale@g mushrooms@w,101,20,1,31,-1",
            "{/eqdata}"
        ])
        let worn = tracker.state.items.worn
        #expect(worn?.isComplete == true)
        #expect(worn?.slots == [WearSlot(rawValue: 3): 3_778_237_244, .portal: 3_708_495_220])
        #expect(tracker.state.items.locations[3_644_385_549] == nil, "no longer listed")
        #expect(tracker.state.items.item(3_778_237_244)?.name.hasSuffix("@w ") == true)
        #expect(tracker.state.items.portals.map(\.location) == [.worn(.portal)])
    }

    /// `session-20260925-060200`, 07:38:37–07:38:59: potions out of the bag,
    /// then one quaffed from it.
    @Test("a bag's list, items taken out and put in, and one quaffed from it")
    func bagContents() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", bagRow, "{/invdata}"])
        feed(&tracker, [
            "{invdata 3629436877}",
            "3882467753,NKGH,@RTrivia Incomplete Healing Potion@w,1,8,0,-1,-1",
            "3917867565,,a potion of cure light,1,8,0,-1,-1",
            "{/invdata}"
        ])
        #expect(tracker.state.items.contents(of: bag)?.objectIDs == [3_882_467_753, 3_917_867_565])
        #expect(tracker.state.items.contents(of: bag)?.isComplete == true)
        feed(&tracker, ["{invmon}5,3882467753,3629436877,-1"])
        #expect(carried(tracker) == [bag, 3_882_467_753])
        #expect(tracker.state.items.item(3_882_467_753) != nil, "the bag's list named it")
        feed(&tracker, ["{invmon}5,3917867565,3629436877,-1", "{invmon}7,3917867565,-1,-1"])
        #expect(tracker.state.items.contents(of: bag)?.objectIDs.isEmpty == true)
        feed(&tracker, ["{invmon}6,3882467753,3629436877,-1"])
        #expect(tracker.state.items.contents(of: bag)?.objectIDs == [3_882_467_753])
        #expect(carried(tracker) == [bag])
    }

    @Test("a bag that leaves your inventory takes its contents")
    func bagLeaves() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", bagRow, "{/invdata}"])
        feed(&tracker, ["{invdata 3629436877}", key, "{/invdata}"])
        feed(&tracker, ["{invmon}3,3629436877,-1,-1"])
        let items = tracker.state.items
        #expect(items.carried?.objectIDs.isEmpty == true)
        #expect(items.bags.isEmpty && items.rows.isEmpty && items.locations.isEmpty)
    }

    /// `session-20260925-060200`, 07:39:43: taken from a bag no list has
    /// named, so its row is unknown until one does.
    @Test("an item from an unlisted bag is there by objectid; a list names it")
    func unnamed() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invmon}5,3916220157,3629436877,-1"])
        #expect(carried(tracker) == [3_916_220_157])
        #expect(tracker.state.items.item(3_916_220_157) == nil)
        feed(&tracker, ["{invdata}", "3916220157,,a sandwich,1,14,0,-1,-1", "{/invdata}"])
        #expect(tracker.state.items.item(3_916_220_157)?.name == "a sandwich")
    }

    /// No recording has vault actions (§4 Q3): handled as dinv does,
    /// structural only. The keyring's are recorded.
    @Test("keyring and vault take an item out of inventory and give it back")
    func keyringAndVault() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", key, "{/invdata}"])
        feed(&tracker, ["{invmon}11,3902842567,-1,-1"])
        #expect(carried(tracker).isEmpty)
        feed(&tracker, ["{invmon}12,3902842567,-1,-1"])
        #expect(carried(tracker) == [3_902_842_567])
        #expect(tracker.state.items.item(3_902_842_567) == nil, "its row left with it")
        feed(&tracker, ["{invmon}9,3902842567,-1,-1"])
        #expect(carried(tracker).isEmpty)
        #expect(feed(&tracker, ["{invmon}10,3902842567,-1,-1"]).entities == [.items])
    }

    @Test("portals are type 20 wherever they are")
    func portals() {
        var tracker = ActionableStateTracker()
        let portal = "3719342960,NKMG,a gate,100,20,0,-1,-1"
        feed(&tracker, ["{invdata}", portal, bagRow, "{/invdata}"])
        feed(&tracker, ["{invdata 3629436877}", "3708495220,NKMGH,a ring,101,20,1,-1,-1", "{/invdata}"])
        #expect(tracker.state.items.portals.map(\.location) == [.carried, .inside(bag)])
        feed(&tracker, ["{invmon}2,3719342960,-1,31"])
        #expect(tracker.state.items.portals.map(\.location) == [.worn(.portal), .inside(bag)])
    }

    @Test("items reach plugins at once and the UI at most once a second (Q5)")
    func liveRefresh() {
        var tracker = ActionableStateTracker()
        #expect(tracker.ingest(line("{invmon}4,1,-1,-1", at: 0)).state) // first sighting
        let soon = tracker.ingest(line("{invmon}4,2,-1,-1", at: 0.3))
        #expect(soon.entities == [.items] && !soon.state)
        #expect(tracker.ingest(line("{invmon}4,3,-1,-1", at: 1.2)).state)
        #expect(tracker.state.status(of: .invmon).arrivals == 3)
    }

    @Test("a fresh connection forgets items")
    func reset() {
        var tracker = ActionableStateTracker()
        feed(&tracker, ["{invdata}", bagRow, "{/invdata}"])
        tracker.reset()
        #expect(tracker.state.items == Items())
    }
}
