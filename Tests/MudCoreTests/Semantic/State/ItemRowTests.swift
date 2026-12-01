import Foundation
@testable import MudCore
import Testing

/// The eight-field item row and the `{invmon}` line (S0b item 4, #84;
/// `docs/plans/S0B_ITEM4_PROPOSAL.md`). Rows are copied from the recordings
/// named on each test.
@Suite("ItemRow and InvmonLine")
struct ItemRowTests {
    /// `docs/AARDWOLF_DATA_FEEDS.md`'s example, as `session-20260925-060200`
    /// lists the bag at 07:41:37.
    @Test("a row reads all eight fields, the name as sent")
    func row() {
        let bag = ItemRow.parse("3629436877,NKGH,a @YBag of @RAardwolf@w,291,11,1,-1,-1")
        #expect(bag == Item(
            objectID: 3_629_436_877,
            flags: "NKGH",
            name: "a @YBag of @RAardwolf@w",
            level: 291,
            type: .container,
            isUnique: true,
            wearSlot: nil,
            timer: nil
        ))
        #expect(bag?.plainName == "a Bag of Aardwolf")
        #expect(bag?.has(.kept) == true && bag?.has(.invisible) == false)
        #expect(bag?.type.name == "Container")
    }

    /// `session-20260925-060200`, 07:38:05: the Key to Eternity, invisible
    /// and timed.
    @Test("a timed key keeps its timer and flags")
    func timedKey() {
        let key = ItemRow.parse("3902842567,KIM,@YKey to Eternity@w,100,13,0,-1,52344")
        #expect(key?.timer == 52344)
        #expect(key?.has(.invisible) == true)
        #expect(key?.type.name == "Key")
        #expect(key?.isUnique == false)
    }

    @Test("names with backslashes, spaces and no flags parse; keyring rows may be indented")
    func edges() {
        // session-20260810-071836, 07:26:36.
        let bell = ItemRow.parse(#"3867123210,NMGH,(Enhanced) /_\\ the dinner bell /_\\,88,7,1,-1,-1"#)
        #expect(bell?.name == #"(Enhanced) /_\\ the dinner bell /_\\"#)
        #expect(ItemRow.parse("   789,,a brass key,1,13,0,-1,-1")?.objectID == 789)
        #expect(ItemRow.parse("789,,a brass key,1,13,0,-1,-1")?.flags.isEmpty == true)
        #expect(ItemRow.parse("1,M,trailing space ,1,8,0,-1,-1")?.name == "trailing space ")
    }

    @Test("what isn't a row is nil")
    func notRows() {
        #expect(ItemRow.parse("You are carrying:") == nil)
        #expect(ItemRow.parse("") == nil)
        #expect(ItemRow.parse("1,M,,10,8,0,-1,-1") == nil) // empty name
        #expect(ItemRow.parse("1,M,a,10,8,2,-1,-1") == nil) // unique is 0 or 1
        #expect(ItemRow.parse("1,M,a,-10,8,0,-1,-1") == nil) // level is unsigned
        #expect(ItemRow.parse("x,M,a,10,8,0,-1,-1") == nil)
        #expect(ItemRow.parse("1,M!,a,10,8,0,-1,-1") == nil)
        #expect(ItemRow.parse("1,M,a,10,8,0,-1") == nil)
    }

    /// `session-20260925-060200`, 06:09:01.
    @Test("an {invitem} row follows its marker; type 23 has no name")
    func invitem() {
        let feather = ItemRow.parse(afterMarkerIn: "{invitem}3917837331,NMGH,an opal feather,1,23,0,-1,-1")
        #expect(feather?.objectID == 3_917_837_331)
        #expect(feather?.type.rawValue == 23)
        #expect(feather?.type.name == nil)
    }

    @Test("an {invmon} line reads action, item, bag and slot")
    func invmon() {
        #expect(InvmonLine.parse("{invmon}6,3795471599,3629436877,-1") == InvmonLine(
            action: .putIntoContainer, objectID: 3_795_471_599, container: 3_629_436_877, slot: nil
        ))
        let worn = InvmonLine.parse("{invmon}2,3867645843,-1,25")
        #expect(worn?.action == .worn && worn?.slot?.name == "second" && worn?.container == nil)
        #expect(InvmonLine.parse("{invmon}8,1,-1,-1") == nil) // no action 8
        #expect(InvmonLine.parse("{invmon}2,1,-1") == nil)
        #expect(WearSlot.portal.name == "portal")
        #expect(WearSlot(rawValue: 28).name == nil)
    }
}
