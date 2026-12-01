import Foundation
@testable import MudCore
import Testing

@Suite("InventorySerials — parse + group + render invdata rows")
struct InventorySerialsTests {
    @Test("Rows parse through the model's ItemRow (keyring/vault rows may be indented)")
    func parseRow() {
        let item = ItemRow.parse("123456,MG,a glowing sword,150,0,0,0,0")
        #expect(item?.objectID == 123_456)
        #expect(item?.flags == "MG")
        #expect(item?.name == "a glowing sword")
        #expect(item?.level == 150)
        #expect(ItemRow.parse("   789,,a brass key,1,0,0,0,0")?.objectID == 789)
        #expect(ItemRow.parse("You are carrying:") == nil)
    }

    @Test("Identical items group, preserving order + collecting serials")
    func grouping() {
        let rows = [
            "1,M,a potion,10,0,0,0,0",
            "2,M,a potion,10,0,0,0,0",
            "3,,a torch,5,0,0,0,0",
            "4,M,a potion,10,0,0,0,0"
        ].compactMap { ItemRow.parse($0) }
        let groups = InventorySerials.group(rows)
        #expect(groups.count == 2)
        #expect(groups[0].name == "a potion")
        #expect(groups[0].ids == ["1", "2", "4"]) // first-seen order preserved
        #expect(groups[0].count == 3)
        #expect(groups[1].name == "a torch")
        #expect(groups[1].count == 1)
    }

    @Test("Render shows count, serials, and level; >3 ids collapse to 'many'")
    func render() {
        let single = InventorySerials.Group(flags: "", name: "a torch", level: 5, ids: ["3"])
        let line = InventorySerials.renderGroup(single)
        #expect(line.contains("a torch"))
        #expect(line.contains("[3]"))
        #expect(line.contains("@G5@W")) // level

        let many = InventorySerials.Group(
            flags: "M", name: "a potion", level: 10, ids: ["1", "2", "4", "9"]
        )
        let line2 = InventorySerials.renderGroup(many)
        #expect(line2.contains("@W( 4) @w")) // count badge when >1
        #expect(line2.contains("[many]")) // >3 serials collapse
        #expect(line2.contains("@B(M)@w")) // magic flag → @B
    }

    @Test("render(rows:) parses, groups, and renders end to end")
    func renderAll() {
        let lines = InventorySerials.render(rows: [
            "1,M,a potion,10,0,0,0,0",
            "2,M,a potion,10,0,0,0,0",
            "not a row"
        ])
        #expect(lines.count == 1)
        #expect(lines[0].contains("a potion"))
        #expect(lines[0].contains("[1,2]"))
    }
}
