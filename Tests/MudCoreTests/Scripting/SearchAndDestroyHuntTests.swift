import Foundation
@testable import MudCore
import Testing

@Suite("Search-and-Destroy — the peek's hunt (D-144)")
struct SearchAndDestroyHuntTests {
    init() {
        SnDFixture.install()
    }

    private typealias Model = SearchAndDestroyModel

    private static func target(
        _ index: Int,
        current: Bool = false,
        dead: Bool = false,
        qty: Int? = nil
    ) -> Model.Target {
        var json = #"{"index": \#(index), "mob": "mob \#(index)", "area": "aylor""#
        if current { json += #", "current": true"# }
        if let qty { json += #", "qty": \#(qty)"# }
        if dead { json += #", "dead": true"# }
        json += "}"
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(Model.Target.self, from: Data(json.utf8))
    }

    private static func model(
        activity: String = "cp",
        targets: [Model.Target],
        quest status: String? = nil,
        questIsTarget: Bool = false
    ) -> Model {
        guard var model = Model.decode(#"{"activity": "\#(activity)", "targets": {}}"#) else {
            preconditionFailure("the empty model must decode")
        }
        model.targets = targets
        model.questIsTarget = questIsTarget
        if let status {
            model.quest = try? JSONDecoder().decode(
                Model.Quest.self,
                from: Data(#"{"status": "\#(status)", "mob": "a cave troll", "killed": \#(status == "3")}"#
                    .utf8)
            )
        }
        return model
    }

    @Test("a quest S&D is hunting leads, even with a campaign target current")
    func questTargetLeads() {
        let snd = Self.model(targets: [Self.target(1, current: true)], quest: "2", questIsTarget: true)
        guard case .quest(let quest, targeted: true) = snd.focus else {
            Issue.record("expected the targeted quest, got \(String(describing: snd.focus))")
            return
        }
        #expect(quest.mob == "a cave troll")
    }

    @Test("S&D's current target leads when it isn't hunting the quest")
    func currentTargetLeads() {
        let snd = Self.model(targets: [Self.target(1), Self.target(2, current: true)], quest: "2")
        #expect(snd.focus == .target(Self.target(2, current: true), targeted: true))
    }

    @Test("with nothing targeted, a live quest leads, then the first living target")
    func untargetedFallbacks() {
        let withQuest = Self.model(targets: [Self.target(1)], quest: "2")
        #expect(withQuest.focus?.isTargeted == false)
        if case .quest = withQuest.focus {} else { Issue.record("expected the quest") }

        let killedQuest = Self.model(targets: [Self.target(1, dead: true), Self.target(2)], quest: "3")
        #expect(killedQuest.focus == .target(Self.target(2), targeted: false))

        #expect(Self.model(targets: [Self.target(1, dead: true)]).focus == nil)
    }

    @Test("upcoming lists living targets after the focus, then wraps")
    func upcomingSkipsDeadAndWraps() {
        let snd = Self.model(targets: [
            Self.target(1), Self.target(2, current: true), Self.target(3, dead: true),
            Self.target(4), Self.target(5, dead: true)
        ])
        #expect(snd.upcoming(limit: 2).map(\.index) == [4, 1])
        #expect(snd.upcoming(limit: 5).map(\.index) == [4, 1])
    }

    @Test("with the quest leading, upcoming starts at the first living target")
    func upcomingUnderQuest() {
        let snd = Self.model(
            targets: [Self.target(1, dead: true), Self.target(2), Self.target(3)],
            quest: "2",
            questIsTarget: true
        )
        #expect(snd.upcoming(limit: 2).map(\.index) == [2, 3])
    }

    @Test("the title names the activity and the targets")
    func titles() {
        let cp = Self.model(targets: [Self.target(1), Self.target(2, dead: true), Self.target(3)])
        #expect(cp.huntTitle == "Campaign · 2")
        #expect(Self.model(activity: "gq", targets: [Self.target(1)]).huntTitle == "Global quest · 1")
        #expect(Self.model(activity: "none", targets: [], quest: "2").huntTitle == "Quest")
        #expect(Self.model(activity: "none", targets: [], quest: "3").huntTitle == "Quest")
        #expect(Self.model(activity: "none", targets: [], quest: "1").huntTitle == "Search & Destroy")
    }

    @Test("with S&D's whole list, the title says how many of how many are")
    func titlesWithTotal() {
        var cp = Self.model(targets: [Self.target(1), Self.target(2), Self.target(3)])
        cp.totalTargets = 13
        #expect(cp.huntTitle == "Campaign · 3 of 13")
        // A global quest counts each mob's quantity, left and total.
        var gq = Self.model(activity: "gq", targets: [Self.target(1, qty: 3), Self.target(2, qty: 2)])
        gq.totalTargets = 9
        #expect(gq.huntTitle == "Global quest · 5 of 9")
        // A total below what's left (a stale list) is left out.
        cp.totalTargets = 2
        #expect(cp.huntTitle == "Campaign · 3")
    }

    @Test("while the quest leads, the title is Quest and the campaign heads its targets")
    func questLeadsTitle() {
        var snd = Self.model(targets: [Self.target(1), Self.target(2)], quest: "2", questIsTarget: true)
        snd.totalTargets = 13
        #expect(snd.huntTitle == "Quest")
        #expect(snd.activityTitle == "Campaign · 2 of 13")
        // Hunting a campaign target again, the campaign leads the title.
        snd.questIsTarget = false
        snd.targets[0].current = true
        #expect(snd.huntTitle == "Campaign · 2 of 13")
    }

    @Test("a campaign is ready only when Aardwolf allows one and none is on")
    func campaignReadiness() {
        var snd = Self.model(activity: "none", targets: [])
        snd.canRequestCampaign = true
        #expect(snd.campaignIsReady)
        #expect(snd.readyLetters == "C")
        snd.canRequestQuest = true
        #expect(snd.readyLetters == "C Q")
        snd.canRequestCampaign = false
        #expect(snd.readyLetters == "Q")
        // Aardwolf says "You may take a campaign at this level" mid-campaign.
        var onCampaign = Self.model(targets: [Self.target(1)])
        onCampaign.canRequestCampaign = true
        onCampaign.playerOnCP = true
        #expect(!onCampaign.campaignIsReady)
        #expect(onCampaign.readyLetters == nil)
    }

    @Test("the bridge publishes a campaign becoming available")
    func publishesCampaignReady() async throws {
        let host = try SearchAndDestroyHost()
        try await host.load()
        try await host.run("xg_draw_window()")
        let before = try #require(await host.model.flatMap(SearchAndDestroyModel.decode))
        #expect(!before.canRequestCampaign)
        // Aardwolf's line once the campaign wait ends.
        _ = await host.process("## You may now take another campaign.")
        let after = try #require(await host.model.flatMap(SearchAndDestroyModel.decode))
        #expect(after.canRequestCampaign)
        #expect(after.campaignIsReady)
    }

    @Test("the bridge publishes the whole campaign from cp info")
    func publishesCampaignTotal() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snd-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // One `Find and kill` line in the campaign's cp info.
        let host = try await SearchAndDestroyCampaignTests.hostWithBuiltCampaign(dir: dir)
        try await host.run("xg_draw_window()")
        let model = try #require(await host.model.flatMap(SearchAndDestroyModel.decode))
        #expect(model.totalTargets == 1)
    }

    @Test("starting a quest during a campaign makes the quest S&D's target")
    func questStartRetargets() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snd-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let host = try await SearchAndDestroyCampaignTests.hostWithBuiltCampaign(dir: dir)
        _ = await host.expandCommand("xcp 1")
        try await host.run("xg_draw_window()")
        let hunting = try #require(await host.model.flatMap(SearchAndDestroyModel.decode))
        #expect(hunting.targets.first?.current == true, "precondition: xcp 1 targets the campaign mob")
        #expect(hunting.questIsTarget == false)

        // The quest GMCP S&D acts on when a quest is taken (`comm.quest`
        // action "start"): target_quest_mob retargets to the quest mob. A
        // start also logs the quest in SnDdb's history table (S&D's schema).
        try await host.run("""
        local s = sqlite3.open(GetInfo(66) .. "/SnDdb.db")
        s:exec[[CREATE TABLE history (id INTEGER PRIMARY KEY, type INTEGER NOT NULL,
          level_taken INTEGER NOT NULL, start_time INTEGER NOT NULL, end_time INTEGER,
          status INTEGER DEFAULT 1, qp_rewards INTEGER DEFAULT 0, tp_rewards INTEGER DEFAULT 0,
          train_rewards INTEGER DEFAULT 0, prac_rewards INTEGER DEFAULT 0,
          gold_rewards INTEGER DEFAULT 0);]]
        s:close()
        """)
        try await host.run(#"""
        quest_status_gmcp({action = "start", targ = "a cat", area = "War of the Wizards",
                           room = "A kennel", timer = 30})
        """#)
        try await host.run("xg_draw_window()")
        let questing = try #require(await host.model.flatMap(SearchAndDestroyModel.decode))
        #expect(questing.questIsTarget)
        #expect(questing.targets.contains(where: \.current) == false)
        guard case .quest(let quest, targeted: true) = questing.focus else {
            Issue.record("expected the quest to lead, got \(String(describing: questing.focus))")
            return
        }
        #expect(quest.mob == "a cat")
    }
}
