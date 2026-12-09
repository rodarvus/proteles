import Foundation
@testable import MudCore
import Testing

/// #87 end to end through the real `SessionController`: what the check sends,
/// what it hides, what it offers, and what each answer does. The store lives
/// in the test sandbox (`ProtelesPaths` redirects under a test runner); each
/// test uses its own character so records never leak between tests.
@Suite("SessionController — feed setup (#87)", .serialized)
struct FeedSetupSessionTests {
    private struct Rig {
        let controller: SessionController
        let conn: InMemoryConnection
        let character: String
    }

    private func makeRig() async throws -> Rig {
        let engine = try ScriptEngine()
        let conn = InMemoryConnection()
        let controller = SessionController(scriptEngine: engine, makeConnection: { conn })
        try await controller.connect(to: .init(host: "test.invalid", port: 23))
        let letters = UUID().uuidString.filter(\.isLetter).prefix(6)
        return Rig(controller: controller, conn: conn, character: "Feedtest\(letters)")
    }

    private func record(_ rig: Rig) -> CharacterFeedSetupRecord {
        SessionController.feedSetupStore()?.load(character: rig.character) ?? CharacterFeedSetupRecord()
    }

    /// Feed `lines` as if received; returns how many were hidden.
    @discardableResult
    private func receive(_ rig: Rig, _ lines: [String]) async -> Int {
        var gagged = 0
        for text in lines {
            gagged += await rig.controller.appendLineThroughScripts(Line(id: LineID(0), text: text)).gagged
        }
        return gagged
    }

    private func nextEvent(_ rig: Rig) async -> FeedSetupEvent? {
        let stream = rig.controller.feedSetupEvents
        return await withTaskGroup(of: FeedSetupEvent?.self) { group in
            group.addTask {
                for await event in stream {
                    return event
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next()
            group.cancelAll()
            return first.flatMap(\.self)
        }
    }

    private func shown(_ rig: Rig) async -> [String] {
        await rig.controller.scrollbackStore.snapshot().map(\.text)
    }

    @Test("First login: asks for the table and invmon, hides the reply, and offers once")
    func firstLoginOffers() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }

        await rig.controller.beginLoginFeedCheck(character: rig.character)
        #expect(rig.conn.sentLines.contains("tags"))

        await rig.controller.noteFeedSetupGMCP(package: "config", json: #"{ "invmon" : "NO" }"#)
        let table = RecordedTagsTable.with("ROOMOBJS", off: true)
        let hidden = await receive(rig, table)

        #expect(hidden == table.count)
        guard case .offer? = await nextEvent(rig) else {
            Issue.record("no offer")
            return
        }
        #expect(record(rig).offered)
        #expect(!record(rig).accepted)
    }

    @Test("The offer lists exactly what's off")
    func offerContents() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        await rig.controller.beginLoginFeedCheck(character: rig.character)
        await rig.controller.noteFeedSetupGMCP(package: "config", json: #"{ "invmon" : "NO" }"#)
        await receive(rig, RecordedTagsTable.with("ROOMOBJS", off: true))

        guard case .offer(let offer)? = await nextEvent(rig) else {
            Issue.record("no offer")
            return
        }
        #expect(offer.character == rig.character)
        #expect(offer.missing == [.roomobjs, .invmon])
    }

    @Test("Turning on: sends each command, the baselines and a re-check; markers on; confirmations hidden")
    func turnOn() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        await rig.controller.noteFeedSetupGMCP(package: "config", json: #"{ "invmon" : "NO" }"#)
        let offer = FeedOffer(character: rig.character, missing: [.roomobjs, .invmon])
        let mark = rig.conn.sendCount

        await rig.controller.respondToFeedOffer(offer, choice: .turnOn, dontCheckAgain: false)

        let sent = rig.conn.sentLines(since: mark)
        #expect(sent == ["eqdata", "slist", "tags roomobjs on", "invmon", "tags"])
        #expect(await nextEvent(rig) == .enableCleanMarkers)
        #expect(record(rig).accepted)
        let hidden = await receive(
            rig,
            ["Tag option roomobjs turned ON", "You will now see inventory update tags."]
        )
        #expect(hidden == 2)
    }

    @Test("invmon is never sent unless GMCP said it's off")
    func invmonNeverBlind() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        let offer = FeedOffer(character: rig.character, missing: [.roomobjs, .invmon])
        let mark = rig.conn.sendCount
        // No GMCP config reply this connection: invmon's state is unknown.
        await rig.controller.respondToFeedOffer(offer, choice: .turnOn, dontCheckAgain: false)
        #expect(!rig.conn.sentLines(since: mark).contains("invmon"))
    }

    @Test("A later login with something off prints one line, and offers nothing")
    func laterLoginWarns() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        SessionController.feedSetupStore()?.save(
            CharacterFeedSetupRecord(offered: true),
            character: rig.character
        )

        await rig.controller.beginLoginFeedCheck(character: rig.character)
        await rig.controller.noteFeedSetupGMCP(package: "config", json: #"{ "invmon" : "YES" }"#)
        await receive(rig, RecordedTagsTable.with("ROOMOBJS", off: true))

        let lines = await shown(rig)
        #expect(lines.contains { $0.hasPrefix("Proteles: ROOMOBJS tags is off.") })
        #expect(await nextEvent(rig) == nil)
    }

    @Test("Checks off: no `tags` at login; accepted: the baselines still go, hidden")
    func checksOffStillSendsBaselines() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        SessionController.feedSetupStore()?.save(
            CharacterFeedSetupRecord(offered: true, accepted: true, checksOff: true),
            character: rig.character
        )
        let mark = rig.conn.sendCount
        await rig.controller.beginLoginFeedCheck(character: rig.character)

        #expect(rig.conn.sentLines(since: mark) == ["eqdata", "slist"])
        let hidden = await receive(rig, [
            "{eqdata}", "3651479894,NGH,a mighty axe,27,5,1,-1,-1", "{/eqdata}",
            "{spellheaders}", "3,acid blast,1,0,0,-1,1", "{/spellheaders}",
            "{recoveries}", "67,Prophecy,0", "{/recoveries}"
        ])
        #expect(hidden == 9)
        // A list the player asks for afterwards is shown.
        #expect(await receive(rig, ["{eqdata}"]) == 0)
    }

    @Test("Without an open check, a table-shaped line is shown")
    func noWindowNoGag() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        #expect(await receive(rig, RecordedTagsTable.lines) == 0)
    }

    @Test("`feeds off` stops the checks and says nothing in the game changed")
    func feedsOff() async throws {
        let rig = try await makeRig()
        defer { Task { await rig.controller.disconnect() } }
        _ = await rig.controller.gmcpState.apply(GMCPMessage(
            package: "char.base",
            json: #"{ "name": "\#(rig.character)" }"#
        ))
        let mark = rig.conn.sendCount
        try await rig.controller.dispatchCommand("feeds off")

        #expect(rig.conn.sentLines(since: mark).isEmpty)
        #expect(record(rig).checksOff)
        #expect(await shown(rig).contains { $0.contains("Nothing in the game was changed") })
    }

    @Test("`feeds` parses on, off and nothing; anything else is usage")
    func parse() {
        #expect(FeedsCommand.parse("feeds") == .status)
        #expect(FeedsCommand.parse("FEEDS ON") == .on)
        #expect(FeedsCommand.parse("feeds off") == .off)
        #expect(FeedsCommand.parse("feeds fix") == .usage)
        #expect(FeedsCommand.parse("feedsx") == nil)
        #expect(FeedsCommand.parse("say feeds") == nil)
    }

    @Test("GMCP config's invmon reads YES and NO; anything else is unknown")
    func invmonFromConfig() {
        #expect(FeedSetupSession.invmon(fromConfig: #"{ "invmon" : "YES" }"#) == true)
        #expect(FeedSetupSession.invmon(fromConfig: #"{ "invmon" : "NO" }"#) == false)
        #expect(FeedSetupSession.invmon(fromConfig: #"{ "prompt" : "YES" }"#) == nil)
    }
}
