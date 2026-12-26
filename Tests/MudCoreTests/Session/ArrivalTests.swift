import Foundation
@testable import MudCore
import Testing

/// A new player's way in (#127, D-153), end to end through the session.
@Suite("Arrival", .serialized)
struct ArrivalTests {
    private final class Box<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Value] = []
        func add(_ value: Value) {
            lock.withLock { all.append(value) }
        }

        var seen: [Value] {
            lock.withLock { all }
        }
    }

    /// Every connection the session makes, newest last.
    private final class Connections: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [InMemoryConnection] = []
        func make() -> InMemoryConnection {
            let conn = InMemoryConnection()
            lock.withLock { all.append(conn) }
            return conn
        }

        var list: [InMemoryConnection] {
            lock.withLock { all }
        }
    }

    private struct Game {
        let session: SessionController
        let connections: Connections
        let answers = Box<LoginAnswers?>()
        let logins = Box<TypedLogin>()

        var conn: InMemoryConnection {
            connections.list.last!
        }

        func output() async -> [String] {
            await session.scrollbackStore.snapshot().map(\.text)
        }
    }

    private func connect(
        guided: Bool = true, autologin: AutologinPlan? = nil, engine: ScriptEngine? = nil
    ) async throws -> Game {
        let connections = Connections()
        let policy = ReconnectPolicy(
            maxAttempts: 5,
            baseDelay: .milliseconds(10),
            maxDelay: .milliseconds(10)
        )
        let session = SessionController(
            scriptEngine: engine, reconnectPolicy: policy, makeConnection: { connections.make() }
        )
        let game = Game(session: session, connections: connections)
        Task { for await value in session.arrival.answers {
            game.answers.add(value)
        } }
        Task { for await value in session.arrival.typedLogins {
            game.logins.add(value)
        } }
        if guided { await session.guideArrival() }
        try await session.connect(to: .init(host: "test.invalid", port: 23), autologin: autologin)
        return game
    }

    private func gmcp(_ text: String) -> [UInt8] {
        [255, 250, 201] + Array(text.utf8) + [255, 240]
    }

    private func enter(
        _ game: Game,
        base: String = #"{ "name": "Rowan", "level": 1, "remorts": 0, "tier": 0 }"#
    ) {
        game.conn.injectInbound([255, 251, 201])
        game.conn.injectInbound(gmcp("char.base \(base)"))
        game.conn.injectInbound(gmcp(#"char.status { "state": 3 }"#))
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await !condition() {
            guard ContinuousClock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: - `new`, once

    @Test("A new character's `new` is sent once: a dropped link doesn't start another")
    func newIsSentOnce() async throws {
        let game = try await connect(autologin: .newCharacter)
        game.conn.injectInbound(Array("What be thy name, adventurer? ".utf8))
        try await waitUntil { game.conn.sentLines.contains("new") }

        await game.conn.disconnect() // the far end closes
        try await waitUntil { game.connections.list.count == 2 }
        game.conn.injectInbound(Array("What be thy name, adventurer? ".utf8))
        try await waitUntil { game.answers.seen.last??.answers.first?.title == "New character" }
        #expect(game.conn.sentLines.isEmpty)
        await game.session.disconnect()
    }

    @Test("An ordinary login is still sent again after a drop, and so is one just saved")
    func loginsAreRepeated() async throws {
        let saved = AutologinPlan(username: "Rowan", password: "hunter2")
        for (plan, remembers) in [(saved, false), (AutologinPlan.newCharacter, true)] {
            let game = try await connect(autologin: plan)
            if remembers { await game.session.rememberLogin(saved) }
            await game.conn.disconnect() // the far end closes
            try await waitUntil { game.connections.list.count == 2 }
            game.conn.injectInbound(Array("What be thy name, adventurer? ".utf8))
            try await waitUntil { game.conn.sentLines == ["Rowan"] }
            await game.session.disconnect()
        }
    }

    // MARK: - Answers

    @Test("Answers come with the question, and go when it's answered")
    func answers() async throws {
        let game = try await connect()
        game.conn.injectInbound(Array("See colours?\n\rUse Color? [Y/N/back] : ".utf8))
        try await waitUntil { game.answers.seen.last??.answers.map(\.command) == ["Y", "N", "back"] }
        try await game.session.send("Y")
        try await waitUntil { game.answers.seen.last == .some(nil) }
        await game.session.disconnect()
    }

    @Test("A refused answer brings the question back with its answers, though not its page")
    func askedAgain() async throws {
        let game = try await connect()
        let question = "Choose your race, '?' to list or 'back' to go back: "
        game.conn.injectInbound(Array("Wolfen   : Agile.\n\rTroll    : Strong.\n\r\(question)".utf8))
        try await waitUntil { game.answers.seen.last??.answers.count == 3 }
        try await game.session.send("wolen")
        game.conn.injectInbound(Array("\n\rThat race does not exist.\n\r\(question)".utf8))
        try await waitUntil { game.answers.seen.count == 3 }
        #expect(game.answers.seen.last??.answers.map(\.title) == ["Wolfen", "Troll", "Back"])
        await game.session.disconnect()
    }

    /// From the recordings of 2026-12-10: the reply to our own `rawcolor on`
    /// can land right after the question and end its line.
    @Test("The name question still offers a new character when another line's text ends it")
    func questionEndedByAReply() async throws {
        let game = try await connect(engine: ScriptEngine())
        game.conn.injectInbound(Array("#### wolf ####\n\rWhat be thy name, adventurer? ".utf8))
        game.conn.injectInbound(Array("## GMCP Raw Color On.\n\r".utf8))
        try await waitUntil { game.answers.seen.last??.answers.first?.command == "new" }
        #expect(game.answers.seen.last??.needsKeyboard == true)
        try await game.session.send("Rowan")
        try await waitUntil { game.answers.seen.last == .some(nil) }
        await game.session.disconnect()

        // Asked for from the start screen, `new` goes out all the same.
        let asked = try await connect(autologin: .newCharacter)
        asked.conn.injectInbound(Array("What be thy name, adventurer? ## GMCP Raw Color On.\n\r".utf8))
        try await waitUntil { asked.conn.sentLines == ["new"] }
        await asked.session.disconnect()
    }

    @Test("Answers typed ahead: each page offers its own, not the pages before it")
    func typedAhead() async throws {
        let game = try await connect()
        let clear = String(repeating: "\n\r", count: 46)
        let classes = "Mage     : Spells.\n\rWarrior  : Fights.\n\rChoose your primary class: "
        let races = "Wolfen   : Agile.\n\rTroll    : Strong.\n\rChoose your race: "
        game.conn.injectInbound(Array((clear + classes).utf8))
        game.conn.injectInbound(Array((clear + races).utf8))
        try await waitUntil { game.answers.seen.last??.answers.isEmpty == false }
        #expect(game.answers.seen.last??.answers.map(\.title) == ["Wolfen", "Troll"])
        await game.session.disconnect()
    }

    @Test("Nothing for a password, in the game, or on the Mac")
    func noAnswers() async throws {
        let game = try await connect()
        game.conn.injectInbound([255, 251, 1] + Array("Really? [Y/N] ".utf8)) // WILL ECHO
        try await Task.sleep(for: .milliseconds(500))
        game.conn.injectInbound([255, 252, 1])
        enter(game)
        game.conn.injectInbound(Array("\n\rUse Color? [Y/N/back] : ".utf8))
        try await Task.sleep(for: .milliseconds(500))
        #expect(game.answers.seen.compactMap(\.self).isEmpty)
        await game.session.disconnect()

        let mac = try await connect(guided: false)
        mac.conn.injectInbound(Array("Use Color? [Y/N/back] : ".utf8))
        try await Task.sleep(for: .milliseconds(500))
        #expect(mac.answers.seen.isEmpty)
        await mac.session.disconnect()
    }

    // MARK: - The login the player typed

    @Test("The last password typed is offered once the character is in, and isn't printed")
    func typedLogin() async throws {
        let game = try await connect()
        for password in ["short", "hunter22", "hunter22"] {
            game.conn.injectInbound([255, 251, 1] + Array("\n\rPassword: ".utf8))
            try await waitUntil { game.session.isServerEchoing }
            try await game.session.send(password)
        }
        #expect(game.logins.seen.isEmpty)
        enter(game)
        try await waitUntil { !game.logins.seen.isEmpty }
        let login = try #require(game.logins.seen.first)
        #expect(login == TypedLogin(character: "Rowan", password: "hunter22"))
        #expect(!"\(login) \(String(reflecting: login))".contains("hunter22"))
        #expect(await !game.output().joined().contains("hunter22"))
        await game.session.disconnect()
    }

    @Test("A saved login, or the Mac, offers nothing")
    func noTypedLogin() async throws {
        let auto = try await connect(autologin: AutologinPlan(username: "Rowan", password: "hunter22"))
        auto.conn.injectInbound(Array("What be thy name, adventurer? ".utf8))
        auto.conn.injectInbound([255, 251, 1] + Array("\n\rPassword: ".utf8))
        try await waitUntil { auto.conn.sentLines.contains("hunter22") }
        enter(auto)
        let mac = try await connect(guided: false)
        mac.conn.injectInbound([255, 251, 1] + Array("Password: ".utf8))
        try await waitUntil { mac.session.isServerEchoing }
        try await mac.session.send("hunter22")
        #expect(await mac.session.arrivalState.typedPassword == nil)
        enter(mac)
        try await Task.sleep(for: .milliseconds(300))
        #expect(auto.logins.seen.isEmpty && mac.logins.seen.isEmpty)
        await auto.session.disconnect()
        await mac.session.disconnect()
    }

    // MARK: - The welcome picture

    @Test("Only the lines before the first question are drawn to fit")
    func welcome() async throws {
        let game = try await connect(engine: ScriptEngine())
        game.conn.injectInbound(Array("#### wolf ####\n\rType NEW.\n\rWhat be thy name, adventurer? ".utf8))
        try await waitUntil { game.answers.seen.last??.needsKeyboard == true }
        try await game.session.send("new")
        game.conn.injectInbound(Array("\n\rWelcome to Aardwolf!\n\r".utf8))
        try await waitUntil { await game.output().count == 5 }
        let fitted = await game.session.scrollbackStore.snapshot().filter(\.fitsWidth).map(\.text)
        #expect(fitted == ["#### wolf ####", "Type NEW."])
        await game.session.disconnect()

        let mac = try await connect(guided: false)
        mac.conn.injectInbound(Array("#### wolf ####\n\r".utf8))
        try await waitUntil { await mac.output().count == 1 }
        #expect(await mac.session.scrollbackStore.snapshot().allSatisfy { !$0.fitsWidth })
        await mac.session.disconnect()
    }

    // MARK: - Quiet

    @Test("Start-up notices are hidden on the way in, and only then")
    func notices() async throws {
        let game = try await connect()
        let loaded = ScriptEffect.note(
            text: "[LevelDB] Loaded (disabled). Use 'ldb on' to start.", foreground: nil, background: nil
        )
        let other = ScriptEffect.note(text: "Something else", foreground: nil, background: nil)
        await game.session.applyScriptEffects([loaded, other])
        enter(game)
        try await waitUntil { await game.session.seenCharInGame }
        await game.session.applyScriptEffects([loaded])
        #expect(await game.output() == ["Something else"])
        await game.session.endStartupNoticeWindow()
        await game.session.applyScriptEffects([loaded])
        #expect(await game.output().count == 2)
        await game.session.disconnect()
    }

    @Test("The reply to our own `maptype` is hidden; the player's next mistake isn't")
    func mapType() async throws {
        let game = try await connect(engine: ScriptEngine())
        let refusal = "[160/160hp] > Sorry Rowan, I don't understand you."
        await game.session.applyScriptEffects([.send("maptype 5")])
        game.conn.injectInbound(Array("\(refusal)\n\r\(refusal)\n\r".utf8))
        try await waitUntil { await !game.output().isEmpty }
        #expect(await game.output() == [refusal])

        // A character that knows it answers otherwise, and that's shown.
        await game.session.applyScriptEffects([.send("maptype 5")])
        game.conn.injectInbound(Array("Your default maptype is 5.\n\r\(refusal)\n\r".utf8))
        try await waitUntil { await game.output().count == 3 }
        await game.session.disconnect()
    }

    @Test("The feeds offer waits for a new character, and only on iOS", arguments: [
        (true, #"{ "name": "A", "level": 1, "remorts": 0, "tier": 0 }"#, false),
        (true, #"{ "name": "A", "level": 2, "remorts": 0, "tier": 0 }"#, true),
        (true, #"{ "name": "A", "level": 1, "remorts": 3, "tier": 0 }"#, true),
        (true, #"{ "name": "A", "level": 1, "remorts": 0, "tier": 1 }"#, true),
        (false, #"{ "name": "A", "level": 1, "remorts": 0, "tier": 0 }"#, true)
    ])
    func feeds(guided: Bool, base: String, checks: Bool) async throws {
        let game = try await connect(guided: guided)
        enter(game, base: base)
        try await waitUntil { await game.session.seenCharInGame }
        let name = "Arrival" + UUID().uuidString.filter(\.isLetter).prefix(6)
        await game.session.beginLoginFeedCheck(character: name)
        #expect(game.conn.sentLines.contains("tags") == checks)
        await game.session.disconnect()
    }
}

private extension SessionController {
    func endStartupNoticeWindow() {
        arrivalState.noticesQuietUntil = .now
    }
}
