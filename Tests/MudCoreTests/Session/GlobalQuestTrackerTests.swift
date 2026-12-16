import Foundation
@testable import MudCore
import Testing

/// D-144: which global quests you can join. Every line is copied from the
/// recordings (`~/Documents/Proteles/Recordings`).
@Suite("Global quest tracker")
struct GlobalQuestTrackerTests {
    static let declaration =
        "Global Quest: Global quest # 8849 has been declared for levels 201 to 201 - between 25 and 199 wins."
    static let lessThanWinsDeclaration =
        "Global Quest: Global quest # 7755 has been declared for levels 1 to 12 - less than 25 wins only."
    private static let declared = [
        GlobalQuestTrackerTests.declaration,
        "Global Quest: The quest will start in 4 ticks and will last for 81 ticks.",
        "Global Quest: See 'Help Global Quests', or, type 'Gquest Join 8849' to take part."
    ]
    private static let started =
        "Global Quest: Global quest # 8849 for levels 201 to 201 - between 25 and 199 wins has now started."

    private func tracker(_ lines: [String], level: Int? = 201) -> GlobalQuestTracker {
        var tracker = GlobalQuestTracker()
        if let level { tracker.observe(level: level) }
        for line in lines {
            _ = tracker.observe(line)
        }
        return tracker
    }

    @Test("The declaration offers the quest, preparing; the start makes it running")
    func declaredThenStarted() {
        let declared = tracker(Self.declared)
        #expect(declared.first == JoinableGlobalQuest(
            number: 8849,
            minLevel: 201,
            maxLevel: 201,
            phase: .preparing
        ))
        #expect(declared.first?.joinCommand == "gq join 8849")
        #expect(tracker(Self.declared + [Self.started]).first?.phase == .running)
    }

    @Test("A start line alone (announced before connecting) offers it running")
    func startedWithoutDeclaration() {
        #expect(tracker([Self.started]).first?.number == 8849)
        #expect(tracker([Self.started]).first?.phase == .running)
    }

    @Test("A 'less than N wins' declaration parses too")
    func lessThanWins() {
        let line = Self.lessThanWinsDeclaration
        #expect(tracker([line], level: 12).first?.maxLevel == 12)
    }

    @Test(
        "Joining, cancelling, winning, extended time and the end all withdraw the offer",
        arguments: [
            "You have now joined Global Quest # 8849. See 'help gquest' for available commands.",
            "Global Quest: Global quest # 8849 has been cancelled due to lack of participants.",
            "Global Quest: Global quest # 8849 has been cancelled due to lack of activity.",
            "Global Quest: Global Quest # 8849 has been won by Vost - 4714th win.",
            "Global Quest: Global Quest # 8849 will go into extended time for 5 more minutes.",
            "Global Quest: No active players remaining. Global Quest # 8849 is now over.",
            "Global Quest: Tervel has completed Global Quest # 8849.",
            "Global Quest # 8849 quest is for levels 201 to 201 - between 25 and 199 wins only."
        ]
    )
    func withdrawn(line: String) {
        #expect(tracker(Self.declared + [line]).joinable.isEmpty)
    }

    @Test("Another quest's ending leaves this one offered")
    func otherQuestEnds() {
        let other = "Global Quest: Global Quest # 8845 has been won by Vost - 4714th win."
        #expect(tracker(Self.declared + [other]).first?.number == 8849)
    }

    @Test("Levelling out of the range withdraws it (7755, declared as you reached 13)")
    func levelledOut() {
        let line = Self.lessThanWinsDeclaration
        #expect(tracker([line], level: 13).joinable.isEmpty)
        var levelling = tracker([line], level: 12)
        levelling.observe(level: 13)
        #expect(levelling.joinable.isEmpty)
    }

    @Test("Other channel lines change nothing")
    func unrelated() {
        var tracker = tracker(Self.declared)
        #expect(tracker.observe("You cannot receive experience while you are in a global quest!") == .ignored)
        let timing = "Global Quest: The quest will start in 4 ticks and will last for 81 ticks."
        #expect(tracker.observe(timing) == .ignored)
        #expect(tracker.first?.number == 8849)
    }

    /// Recording 2026-09-07: joined 827, then its start line arrived; the
    /// first build offered it again until "You are no longer part of".
    @Test("Once joined, the start line doesn't offer it again")
    func startAfterJoin() {
        let joined = "You have now joined Global Quest # 8849. See 'help gquest' for available commands."
        #expect(tracker(Self.declared + [joined, Self.started]).joinable.isEmpty)
    }

    @Test(
        "Leaving it, or gq check's 'not yet started' (participants only), settles it too",
        arguments: [
            "You are no longer part of Global Quest # 8849 and will be unable to rejoin.",
            "Global Quest # 8849 has not yet started."
        ]
    )
    func participantLines(line: String) {
        #expect(tracker(Self.declared + [line, Self.started]).joinable.isEmpty)
    }

    // MARK: - gq list

    private static let listing = [
        "Num   Type              From  To  Status     Timer Players",
        "----- ----------------- ---- ---- ---------- ----- -------",
        " 5520 25 to 199 wins      77   88 Preparing      3       0 ***",
        " 5519 200 Wins or more   156  170 Active        99       0 ",
        " 5518 Less than 25 wins   41   52 Active        76       1 ",
        "[2619/4115hp 2516/3681mn 999/999mv 24qt 1801tnl]>"
    ]

    @Test("gq list offers the *** rows only, and marks every table line")
    func listingRows() {
        var tracker = GlobalQuestTracker()
        tracker.observe(level: 87)
        let dispositions = Self.listing.map { tracker.observe($0) }
        #expect(dispositions == [.listing, .listing, .listing, .listing, .listing, .ignored])
        #expect(tracker.joinable == [JoinableGlobalQuest(
            number: 5520,
            minLevel: 77,
            maxLevel: 88,
            phase: .preparing
        )])
        #expect(!tracker.isReadingListing)
    }

    @Test("An Active *** row is offered running; Extended never is")
    func listingPhases() {
        let rows = [
            "Num   Type              From  To  Status     Timer Players",
            "----- ----------------- ---- ---- ---------- ----- -------",
            " 8001 Less than 25 wins   85   96 Active         2       1 ***",
            " 8000 Less than 25 wins   85   96 Extended       2       1 ***",
            ""
        ]
        let read = tracker(rows, level: 90)
        #expect(read.joinable.map(\.number) == [8001])
        #expect(read.first?.phase == .running)
    }

    /// Recording 2026-12-13: after `gq join 8000`, `gq list` showed 8000
    /// with one player and no `***`.
    @Test("A row without *** (joined, or not for you) isn't brought back by its start line")
    func listedWithoutMark() {
        let rows = [
            "Num   Type              From  To  Status     Timer Players",
            "----- ----------------- ---- ---- ---------- ----- -------",
            " 8849 25 to 199 wins     201  201 Preparing      2       1 ",
            ""
        ]
        #expect(tracker(rows + [Self.started]).joinable.isEmpty)
    }

    @Test("An empty table clears what was known")
    func emptyListing() {
        let empty = [
            "Num   Type              From  To  Status     Timer Players",
            "----- ----------------- ---- ---- ---------- ----- -------",
            "[2564/2615hp 2460/2682mn 2134/2134mv 3qt 431tnl] Dbl: 8>"
        ]
        #expect(tracker(Self.declared + empty).joinable.isEmpty)
    }
}

@Suite("SessionController — joinable global quests (D-144)", .serialized)
struct SessionGlobalQuestTests {
    private func feed(_ session: SessionController, _ lines: [String]) async -> [Int] {
        var displayed: [Int] = []
        for (index, text) in lines.enumerated() {
            await displayed.append(session.appendLineThroughScripts(Line(
                id: LineID(UInt64(index + 1)),
                text: text
            )).displayed)
        }
        return displayed
    }

    @Test("Tracking on, a declaration is published and its lines stay visible")
    func publishesDeclaration() async {
        let session = SessionController()
        await session.trackGlobalQuests()
        let shown = await feed(session, [
            GlobalQuestTrackerTests.declaration
        ])
        #expect(shown == [1])
        var iterator = session.joinableGlobalQuests.makeAsyncIterator()
        #expect(await iterator.next()?.first?.number == 8849)
        #expect(await session.globalQuests.first?.number == 8849)
    }

    @Test("The quiet login gq list is hidden; the line after it is shown")
    func quietListingHidden() async {
        let session = SessionController()
        await session.trackGlobalQuests()
        await session.openQuietGlobalQuestListForTesting()
        let shown = await feed(session, [
            "Num   Type              From  To  Status     Timer Players",
            "----- ----------------- ---- ---- ---------- ----- -------",
            " 5520 25 to 199 wins      77   88 Preparing      3       0 ***",
            "[2619/4115hp 2516/3681mn 999/999mv 24qt 1801tnl]>",
            "Num   Type              From  To  Status     Timer Players"
        ])
        // The window closed with the table: a list the player types is shown.
        #expect(shown == [0, 0, 0, 1, 1])
        #expect(await session.globalQuests.first?.number == 5520)
    }

    @Test("A gq list the player types is shown")
    func typedListingShown() async {
        let session = SessionController()
        await session.trackGlobalQuests()
        let shown = await feed(session, [
            "Num   Type              From  To  Status     Timer Players",
            " 5520 25 to 199 wins      77   88 Preparing      3       0 ***"
        ])
        #expect(shown == [1, 1])
    }

    @Test("Tracking off (the Mac), nothing is read")
    func macUnchanged() async {
        let session = SessionController()
        await session.openQuietGlobalQuestListForTesting()
        let shown = await feed(session, [
            "Num   Type              From  To  Status     Timer Players",
            GlobalQuestTrackerTests.declaration
        ])
        #expect(shown == [1, 1])
        #expect(await session.globalQuests.joinable.isEmpty)
    }
}

extension SessionController {
    /// Open the quiet window without sending, as the login list does.
    func openQuietGlobalQuestListForTesting() {
        globalQuestListQuietUntil = Date().addingTimeInterval(Self.globalQuestListWindow)
    }
}
