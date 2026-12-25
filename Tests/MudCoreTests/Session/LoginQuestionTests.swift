import Foundation
@testable import MudCore
import Testing

/// Aardwolf's login questions don't end their line (#126). The bytes here are
/// the shapes in the macOS recording of 2026-12-25, with other names.
@Suite("Login questions", .serialized)
struct LoginQuestionTests {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String?] = []
        func add(_ text: String?) {
            lock.withLock { all.append(text) }
        }

        var seen: [String?] {
            lock.withLock { all }
        }
    }

    private struct Game {
        let session: SessionController
        let conn: InMemoryConnection
        let shown: Box

        /// The output, as the player reads it.
        func output() async -> [String] {
            await session.scrollbackStore.snapshot().map(\.text)
        }
    }

    private func connect(autologin: AutologinPlan? = nil) async throws -> Game {
        let conn = InMemoryConnection()
        let session = SessionController(makeConnection: { conn })
        let shown = Box()
        let updates = session.loginQuestions.updates
        Task { for await line in updates {
            shown.add(line?.text)
        } }
        try await session.connect(to: .init(host: "test.invalid", port: 23), autologin: autologin)
        return Game(session: session, conn: conn, shown: shown)
    }

    private func status(_ state: Int) -> [UInt8] {
        [255, 250, 201] + Array(#"char.status { "state": \#(state) }"#.utf8) + [255, 240]
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await !condition() {
            guard ContinuousClock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("A waiting question is shown, and answering it puts it above the answer")
    func shownThenSettled() async throws {
        let game = try await connect()
        game.conn.injectInbound(Array("Welcome.\n\rWhat be thy name, adventurer? ".utf8))
        try await waitUntil { game.shown.seen.last == "What be thy name, adventurer? " }
        #expect(await game.output() == ["Welcome."])

        try await game.session.send("new")
        #expect(await game.output() == ["Welcome.", "What be thy name, adventurer? ", "new"])
        try await waitUntil { game.shown.seen.last == .some(nil) }

        // The line feed that would have ended it makes no blank line; the
        // next question shows in its turn.
        game.conn.injectInbound(Array("\n\rPick a name.\n\rName: ".utf8))
        try await waitUntil { game.shown.seen.last == "Name: " }
        #expect(await game.output() == ["Welcome.", "What be thy name, adventurer? ", "new", "Pick a name."])
        await game.session.disconnect()
    }

    @Test("A password question is shown; the password isn't")
    func password() async throws {
        let game = try await connect()
        game.conn.injectInbound([255, 251, 1] + Array("Password: ".utf8)) // WILL ECHO
        try await waitUntil { game.shown.seen.last == "Password: " }
        try await game.session.send("hunter2")
        #expect(await game.output() == ["Password: "])
        await game.session.disconnect()
    }

    @Test("A line that arrives in two pieces stays whole, even if it showed")
    func splitLineIsWhole() async throws {
        let game = try await connect()
        game.conn.injectInbound(Array("Not an Imm ".utf8))
        try await waitUntil { game.shown.seen.last == "Not an Imm " }
        game.conn.injectInbound(Array("was kidnapped.\n\r".utf8))
        try await waitUntil { await game.output() == ["Not an Imm was kidnapped."] }
        try await waitUntil { game.shown.seen.last == .some(nil) }
        await game.session.disconnect()
    }

    @Test("Nothing once the character is in the game")
    func notInGame() async throws {
        let game = try await connect()
        game.conn.injectInbound([255, 251, 201])
        game.conn.injectInbound(status(2) + Array("Choose your race: ".utf8))
        try await waitUntil { game.shown.seen.last == "Choose your race: " }
        game.conn.injectInbound(status(3))
        try await waitUntil { game.shown.seen.last == .some(nil) }
        let count = game.shown.seen.count
        game.conn.injectInbound(Array("\n\r[160/160hp] > ".utf8))
        try await Task.sleep(for: .milliseconds(600))
        #expect(game.shown.seen.count == count)
        // And sending a command doesn't cut the prompt off its line.
        try await game.session.send("look")
        #expect(await !game.output().contains("[160/160hp] > "))
        await game.session.disconnect()
    }

    @Test("Autologin's own questions don't flash by; a refusal still shows")
    func autologin() async throws {
        let game = try await connect(autologin: AutologinPlan(username: "Tester", password: "hunter2"))
        game.conn.injectInbound(Array("What be thy name, adventurer? ".utf8))
        try await waitUntil { game.conn.sentLines.contains("Tester") }
        try await Task.sleep(for: .milliseconds(600))
        #expect(game.shown.seen.compactMap(\.self).isEmpty)
        game.conn.injectInbound(Array("\n\rPassword: ".utf8))
        try await waitUntil { game.conn.sentLines.contains("hunter2") }
        // The wrong password: the game asks again, in the same words.
        game.conn.injectInbound(Array("\n\rWrong password.\n\rPassword: ".utf8))
        try await waitUntil { game.shown.seen.last == "Password: " }
        await game.session.disconnect()
    }

    @Test("Disconnecting takes it away")
    func disconnecting() async throws {
        let game = try await connect()
        game.conn.injectInbound(Array("Password: ".utf8))
        try await waitUntil { game.shown.seen.last == "Password: " }
        await game.session.disconnect()
        try await waitUntil { game.shown.seen.last == .some(nil) }
    }

    @Test("Low HP isn't announced while a character is being created")
    func noNotificationsBeforeTheGame() async throws {
        let conn = InMemoryConnection()
        let session = SessionController(makeConnection: { conn })
        await session.setNotificationsEnabled(true)
        await session.setCustomNotificationRules([NotificationRule(trigger: .hpBelow(25))])
        let notes = Box()
        let stream = session.notifications
        Task { for await note in stream {
            notes.add(note.title)
        } }
        try await session.connect(to: .init(host: "test.invalid", port: 23))
        func gmcp(_ text: String) {
            conn.injectInbound([255, 250, 201] + Array(text.utf8) + [255, 240])
        }
        conn.injectInbound([255, 251, 201])
        gmcp(#"char.maxstats { "maxhp": 100, "maxmana": 100, "maxmoves": 100 }"#)
        gmcp(#"char.vitals { "hp": 1, "mana": 1, "moves": 1 }"#)
        gmcp(#"char.status { "state": 2 }"#)
        try await Task.sleep(for: .milliseconds(300))
        #expect(notes.seen.isEmpty)
        // In the game, the same vitals do count.
        gmcp(#"char.status { "state": 3 }"#)
        gmcp(#"char.vitals { "hp": 1, "mana": 1, "moves": 1 }"#)
        try await waitUntil { !notes.seen.isEmpty }
        await session.disconnect()
    }
}
