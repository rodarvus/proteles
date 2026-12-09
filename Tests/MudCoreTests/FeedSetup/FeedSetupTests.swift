import Foundation
@testable import MudCore
import Testing

/// #87 (`docs/plans/TAG_SETUP_PROPOSAL.md`). The table is the bare `tags`
/// command's reply as recorded in `session-20260907-070552`, verbatim,
/// including its trailing spaces.
enum RecordedTagsTable {
    static let lines = [
        "Tag Name      Description                                             Status    ",
        "------------  ------------------------------------------------------- ------   ",
        "BIGMAP        Display tags/keyword around bigmap: {BIGMAP}            YES",
        "CHANNELS      Display tags around channels - {chan ch=name}           NO ",
        "COORDS        Display coordinates while on continents: {coords}       YES",
        "EDITORS       Display tags when entering / leaving editors: {edit/}   NO ",
        "EQUIP         Display tags when viewing own equipment: {equip/}       NO ",
        "EXITS         Display tags around autoexits: {exits}                  YES",
        "HELPS         Display tags around help and help headers.              YES",
        "INV           Display tags when viewing own inventory: {inventory/}   NO ",
        "MAP           Display tags around map: <MAPSTART> <MAPEND>            YES",
        "MAPEXITS      Adds room exits within maptags                          YES",
        "MAPNAMES      Adds room name within maptags                           YES",
        "QUIET         Temporarily turns all other tags on/off:                NO ",
        "ROOMDESCS     Display tags around descs {rdesc}                       YES",
        "ROOMNAMES     Display tags around roomnames when moving: {rname}      YES",
        "SAYS          Display tags around says: {say}                         NO ",
        "SCORE         Display tags around score: {score}                      NO ",
        "SKILLGAINS    Display tags when you gain/increase a skill/spell       YES",
        "SPELLUPS      Display tags on spellups - multiple tags                YES",
        "TELLS         Display tags around tells - {tell}                      NO ",
        "TELOPTS       See output when client auto sets flags.                 NO ",
        "MAPDATA       Experimental - does nothing yet.                        NO ",
        "ROOMCHARS     Display tags around characters in a room.               YES",
        "ROOMOBJS      Display tags around items in a room.                    YES",
        "SCAN          See tags around scan output.                            YES",
        "REPOP         See tags around repop messages.                         NO ",
        "COMMANDS      See tags around game commands (TEST only).              NO ",
        "WHERE         See tags around where commands.                         NO ",
        "Global tags option (tags on/off) is On."
    ]

    /// The same table with `family` switched to NO.
    static func with(_ family: String, off: Bool) -> [String] {
        lines.map { line in
            guard line.hasPrefix(family + " ") else { return line }
            return off ? line.replacingOccurrences(of: "YES", with: "NO ") : line
        }
    }
}

@Suite("TagsTableReader")
struct TagsTableReaderTests {
    @Test("The recorded table parses: every row, the global line, and every line hidden")
    func recordedTable() {
        var reader = TagsTableReader()
        let verdicts = RecordedTagsTable.lines.map { reader.consume($0) }

        #expect(verdicts.dropLast().allSatisfy { $0 == .gag })
        #expect(verdicts.last == .finished)
        #expect(reader.isFinished)
        #expect(reader.report.families.count == 27)
        #expect(reader.report.families["ROOMCHARS"] == true)
        #expect(reader.report.families["CHANNELS"] == false)
        #expect(reader.report.globalTagsOn == true)
    }

    @Test("Output before the header, and between rows, passes through")
    func interleavedOutput() throws {
        var reader = TagsTableReader()
        let prompt = "[40509/57812hp 18848/18887mn 21072/21730mv 541tnl Enemy: 2%] Dbl: 3>"
        let combat = "*[10] Your shock does UNBELIEVABLE things to a whisperwing! [13186]"

        let step1 = reader.consume(combat)
        #expect(step1 == .pass)
        let step2 = reader.consume(prompt)
        #expect(step2 == .pass)
        let step3 = reader.consume(RecordedTagsTable.lines[0])
        #expect(step3 == .gag)
        let step4 = reader.consume(RecordedTagsTable.lines[1])
        #expect(step4 == .gag)
        let step5 = reader.consume(combat)
        #expect(step5 == .pass)
        let step6 = reader.consume(RecordedTagsTable.lines[2])
        #expect(step6 == .gag)
        let step7 = try reader.consume(#require(RecordedTagsTable.lines.last))
        #expect(step7 == .finished)
        // After the table, nothing more is hidden.
        let step8 = reader.consume(RecordedTagsTable.lines[2])
        #expect(step8 == .pass)
    }

    @Test("A header glued to the end of a prompt line is still found")
    func headerAfterPrompt() {
        var reader = TagsTableReader()
        let glued = "[160/160hp 150/150mn 500/500mv 0qt 1000tnl] > " + RecordedTagsTable.lines[0]
        let step9 = reader.consume(glued)
        #expect(step9 == .gag)
        #expect(reader.sawHeader)
    }

    @Test("Rows are not read before the header")
    func noRowsBeforeHeader() {
        var reader = TagsTableReader()
        let step10 = reader.consume(RecordedTagsTable.lines[2])
        #expect(step10 == .pass)
        #expect(reader.report.families.isEmpty)
    }

    @Test("Global tags switched off reads as off")
    func globalOff() {
        var reader = TagsTableReader()
        _ = reader.consume(RecordedTagsTable.lines[0])
        let step11 = reader.consume("Global tags option (tags on/off) is Off.")
        #expect(step11 == .finished)
        #expect(reader.report.globalTagsOn == false)
    }

    @Test("The game's config table is not mistaken for the tags table")
    func configTableIsNotTags() {
        var reader = TagsTableReader()
        let config = "[160/160hp 150/150mn 500/500mv 0qt 1000tnl] > Command      Description"
            + "                                     Status    "
        let step12 = reader.consume(config)
        #expect(step12 == .pass)
        #expect(!reader.sawHeader)
    }
}

@Suite("FeedSettingsReport")
struct FeedSettingsReportTests {
    private func report(_ lines: [String], invmon: Bool?) -> FeedSettingsReport {
        var reader = TagsTableReader()
        for line in lines {
            _ = reader.consume(line)
        }
        var report = reader.report
        report.invmon = invmon
        return report
    }

    @Test("Everything on: nothing is missing")
    func allOn() {
        #expect(report(RecordedTagsTable.lines, invmon: true).missing.isEmpty)
    }

    @Test("A family off and invmon off are both missing, in order")
    func someOff() {
        let lines = RecordedTagsTable.with("ROOMOBJS", off: true)
        #expect(report(lines, invmon: false).missing == [.roomobjs, .invmon])
    }

    @Test("Unknown is never reported missing: silence is not off")
    func unknownIsNotMissing() {
        #expect(report(RecordedTagsTable.lines, invmon: nil).missing.isEmpty)
        #expect(FeedSettingsReport().missing.isEmpty)
    }

    @Test("D-123: the comms families are never in the list, even when off")
    func commsNeverChecked() {
        let names = FeedSetting.allCases.compactMap(\.tableName)
        #expect(!names.contains("CHANNELS"))
        #expect(!names.contains("TELLS"))
        #expect(!names.contains("SAYS"))
        #expect(names.contains("EXITS"))
    }

    @Test("Each setting's command turns it on; invmon is the bare toggle")
    func commands() {
        #expect(FeedSetting.roomobjs.enableCommand == "tags roomobjs on")
        #expect(FeedSetting.globalTags.enableCommand == "tags on")
        #expect(FeedSetting.invmon.enableCommand == "invmon")
    }
}

@Suite("Feed setup confirmations and baselines")
struct FeedSetupReplyTests {
    @Test("The game's confirmations match; other lines don't")
    func confirmations() {
        #expect(FeedSetupConfirmation.matches("Tag option roomobjs turned ON"))
        #expect(FeedSetupConfirmation.matches("You will now see inventory update tags."))
        #expect(!FeedSetupConfirmation.matches("Tag option roomobjs turned OFF"))
        #expect(!FeedSetupConfirmation.matches("You will no longer see inventory update tags."))
    }

    @Test("Baseline blocks are hidden from open to close, and only those")
    func solicitedBlocks() {
        var blocks = SolicitedBlocks(expected: ["eqdata", "spellheaders", "recoveries"])
        let step13 = blocks.consume("[52500/62051hp 20638/20758mn]>")
        #expect(!step13)
        let step14 = blocks.consume("{eqdata}")
        #expect(step14)
        let step15 = blocks.consume("3651479894,NGH,a mighty axe,27,5,1,-1,-1")
        #expect(step15)
        let step16 = blocks.consume("{/eqdata}")
        #expect(step16)
        #expect(!blocks.isFinished)
        let step17 = blocks.consume("{spellheaders}")
        #expect(step17)
        let step18 = blocks.consume("3,acid blast,1,0,0,-1,1")
        #expect(step18)
        let step19 = blocks.consume("{/spellheaders}")
        #expect(step19)
        let step20 = blocks.consume("{recoveries}")
        #expect(step20)
        let step21 = blocks.consume("67,Prophecy,0")
        #expect(step21)
        let step22 = blocks.consume("{/recoveries}")
        #expect(step22)
        #expect(blocks.isFinished)
        // Once finished, a later list the player asks for is shown.
        let step23 = blocks.consume("{eqdata}")
        #expect(!step23)
    }
}

@Suite("CharacterFeedSetupStore")
struct CharacterFeedSetupStoreTests {
    @Test("A record round-trips per character, case-insensitively")
    func roundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("feedsetup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CharacterFeedSetupStore(directory: dir)

        #expect(store.load(character: "Wuroth") == CharacterFeedSetupRecord())
        store.save(CharacterFeedSetupRecord(offered: true, accepted: true), character: "Wuroth")
        #expect(store.load(character: "wuroth").accepted)
        #expect(!store.load(character: "Rodarvus").offered)
    }

    @Test("A key can't escape the directory")
    func safeKey() {
        #expect(CharacterFeedSetupStore.key(for: "../../etc/passwd") == "etcpasswd")
        #expect(CharacterFeedSetupStore.key(for: "") == "unknown")
    }
}
