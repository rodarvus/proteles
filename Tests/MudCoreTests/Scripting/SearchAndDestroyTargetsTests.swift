import Foundation
@testable import MudCore
import Testing

/// S&D's campaign list reaching the state model (S0b item 6, #84;
/// `docs/plans/S0B_ITEM6_PROPOSAL.md` Q2, Q4, Q5), through the real plugin:
/// its own publish leaves the host as `.searchAndDestroyModel` carrying the
/// keyword S&D stored, and the session feeds that to both the panel and the
/// tracker, and only that.
@Suite("Search-and-Destroy — targets for the state model", .serialized)
struct SearchAndDestroyTargetsTests {
    init() {
        SnDFixture.install()
    }

    /// A host that has scraped a one-target area campaign (the
    /// `fullScrapeBuildsTargetListWithShortMob` setup, with hermetic DBs).
    private func campaignHost(in dir: URL) async throws -> (SearchAndDestroyHost, [ScriptEffect]) {
        let host = try SearchAndDestroyHost()
        await host.configure(directory: dir.path)
        try await host.load()
        _ = try await host.run("""
        local m = sqlite3.open(GetInfo(66) .. WorldName() .. ".db")
        m:exec[[CREATE TABLE areas (uid TEXT NOT NULL, name TEXT, texture TEXT,
          color TEXT, flags TEXT NOT NULL DEFAULT '', PRIMARY KEY(uid));
          INSERT INTO areas (uid, name) VALUES ('wow', 'War of the Wizards');]]
        m:close()
        local s = sqlite3.open(GetInfo(66) .. "/SnDdb.db")
        s:exec[[CREATE TABLE mobs (mob TEXT NOT NULL COLLATE NOCASE,
          room TEXT NOT NULL COLLATE NOCASE, roomid INTEGER NOT NULL,
          zone TEXT NOT NULL, seen_count INTEGER NOT NULL DEFAULT 0,
          kill_count INTEGER NOT NULL DEFAULT 0, UNIQUE(mob, roomid));
          CREATE TABLE mob_keyword_exceptions (area_name TEXT NOT NULL,
          mob_name TEXT NOT NULL, keyword TEXT NOT NULL,
          UNIQUE(area_name, mob_name));
          INSERT INTO mobs (mob, room, roomid, zone) VALUES ('a city guard', 'A gate', 1, 'wow');]]
        s:close()
        """)
        var effects: [ScriptEffect] = []
        func feed(_ lines: [String]) async {
            for line in lines {
                effects += await host.process(line).effects
            }
        }
        _ = await host.scanForActivity()
        await feed([
            "Level Taken........: [ 150 ]",
            "The targets for this campaign are:",
            "Find and kill 1 * a city guard (War of the Wizards)",
            ""
        ])
        _ = try await host.run(#"EnableTrigger("trg_cp_check_line", true)"#)
        await feed([
            "You still have to kill * a city guard (War of the Wizards)",
            "Note: Dead means that the target is dead, not that you have killed it.",
            ""
        ])
        return (host, effects)
    }

    private func temporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snd-targets-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("the host's own publish is .searchAndDestroyModel, with S&D's stored keyword")
    func publishCarriesKeyword() async throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (host, effects) = try await campaignHost(in: dir)
        #expect(effects.contains { if case .searchAndDestroyModel = $0 { true } else { false } })
        #expect(!effects.contains { if case .publishModel = $0 { true } else { false } })
        let model = try #require(await host.model.flatMap(SearchAndDestroyModel.decode))
        let target = try #require(model.targets.first)
        #expect(target.mob == "a city guard")
        let keyword = try #require(target.keyword)
        #expect(!keyword.isEmpty)
        // gmkw guesses with math.random: a redraw must publish the keyword
        // S&D stored, never a fresh guess.
        for _ in 0..<5 {
            _ = try await host.run("xg_draw_window()")
            let again = await host.model.flatMap(SearchAndDestroyModel.decode)
            #expect(again?.targets.first?.keyword == keyword)
        }
    }

    @Test("the session feeds S&D's publish to the panel and the state model")
    func sessionRoutesToBoth() async throws {
        let engine = try ScriptEngine()
        let session = SessionController(scriptEngine: engine, makeConnection: { InMemoryConnection() })
        var models = session.publishedModels.makeAsyncIterator()
        let json = #"{"activity":"cp","player_on_cp":true,"#
            + #""targets":[{"index":1,"mob":"a dog","keyword":"dog"}]}"#
        await session.applyScriptEffects([.searchAndDestroyModel(json)])
        #expect(await models.next() == json, "the S&D panel still receives every S&D publish")
        let list = try #require(await engine.actionableState.targets.list)
        #expect(list.activity == .campaign && list.targets.first?.keyword == "dog")
    }

    @Test("another plugin's publish reaches the panel stream but never the state model")
    func otherPublishIgnored() async throws {
        let engine = try ScriptEngine()
        let session = SessionController(scriptEngine: engine, makeConnection: { InMemoryConnection() })
        var models = session.publishedModels.makeAsyncIterator()
        let json = #"{"activity":"cp","targets":[]}"#
        await session.applyScriptEffects([.publishModel(json)])
        #expect(await models.next() == json)
        #expect(await engine.actionableState.targets.list == nil)
    }

    @Test("attaching a host seeds the state model with its last publish (Q5)")
    func attachSeeds() async throws {
        let dir = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (host, _) = try await campaignHost(in: dir)
        let engine = try ScriptEngine()
        let session = SessionController(scriptEngine: engine, makeConnection: { InMemoryConnection() })
        await session.attachSearchAndDestroy(host)
        let list = try #require(await engine.actionableState.targets.list)
        #expect(list.activity == .campaign && list.onCampaign)
        #expect(list.targets.map(\.mob) == ["a city guard"])
    }
}
