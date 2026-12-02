import Foundation
@testable import MudCore
import Testing

/// The `slist` rows and the spellup tags' numbers (S0b item 5, #84;
/// `docs/plans/S0B_ITEM5_PROPOSAL.md`). Rows are copied from
/// `session-20260925-060200`'s `slist hsp` at 06:02:02 unless a test says
/// otherwise.
@Suite("SpellRow")
struct SpellRowTests {
    @Test("a row reads all seven fields; the duration is the affect's seconds left")
    func row() {
        let absorb = SpellRow.parse("317,absorb,2,1095,100,-1,1")
        #expect(absorb?.spell == Spell(
            number: 317, name: "absorb", target: .spellup, practiced: 100, recovery: nil, isSkill: false
        ))
        #expect(absorb?.seconds == 1095)
        #expect(absorb?.spell.target.name == "spellup")
    }

    @Test("names with spaces, skills, recoveries and unpracticed rows")
    func edges() {
        #expect(SpellRow.parse("97,adrenaline control,3,220,100,-1,1")?.spell.name == "adrenaline control")
        let ambush = SpellRow.parse("547,ambush,0,0,0,5,2")?.spell
        #expect(ambush?.isSkill == true && ambush?.recovery == 5 && ambush?.isLearned == false)
        #expect(ambush?.target == .special)
        #expect(SpellRow.parse("3,acid blast,1,0,0,-1,1")?.spell.target == .attack)
    }

    @Test("what isn't a row is nil")
    func notRows() {
        #expect(SpellRow.parse("") == nil)
        #expect(SpellRow.parse("...") == nil)
        #expect(SpellRow.parse("SN, Name, target, duration, Pct, recovery, type") == nil)
        #expect(SpellRow.parse("1,,2,0,0,-1,1") == nil) // empty name
        #expect(SpellRow.parse("1,a,2,0,0,-1,3") == nil) // type is 1 or 2
        #expect(SpellRow.parse("1,a,2,-5,0,-1,1") == nil) // duration is unsigned
        #expect(SpellRow.parse("1,a,2,0,0,-1") == nil)
    }

    @Test("a recovery row reads number, name and seconds left")
    func recovery() {
        let quickstab = SpellRow.parseRecovery("50,Quickstab,268")
        #expect(quickstab?.number == 50 && quickstab?.name == "Quickstab" && quickstab?.seconds == 268)
        #expect(SpellRow.parseRecovery("18,Shielding Timeout,0")?.name == "Shielding Timeout")
        #expect(SpellRow.parseRecovery("50,Quickstab") == nil)
        #expect(SpellRow.parseRecovery("...") == nil)
    }

    @Test("a tag line's numbers, exactly as many as asked for")
    func numbers() {
        #expect(SpellRow.numbers(afterMarkerIn: "{sfail}58,0,2,-1", count: 4) == [58, 0, 2, -1])
        #expect(SpellRow.numbers(afterMarkerIn: "{affoff}97", count: 1) == [97])
        #expect(SpellRow.numbers(afterMarkerIn: "{recon}50,327", count: 1) == nil)
        #expect(SpellRow.numbers(afterMarkerIn: "{affon}x,1", count: 2) == nil)
        #expect(SpellRow.numbers(afterMarkerIn: "{affon}", count: 1) == nil)
    }

    @Test("failure reasons read as S0a's table names them; undocumented codes stay numbers")
    func reasons() {
        #expect(CastFailureReason.notEnoughMana.name == "not_enough_mana")
        #expect(CastFailureReason(rawValue: 7).name == nil)
        #expect(SpellTarget(rawValue: 9).name == nil)
    }
}
