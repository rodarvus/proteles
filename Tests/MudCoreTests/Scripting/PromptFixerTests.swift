import Foundation
@testable import MudCore
import Testing

@Suite("Prompt Fixer (#128)")
struct PromptFixerTests {
    private func prompts(_ main: String, _ battle: String = "") -> String {
        let data = try? JSONSerialization.data(withJSONObject: ["main": main, "battle": battle])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    private func sent(_ effects: [ScriptEffect]) -> [String] {
        effects.compactMap { if case .sendNoEcho(let line) = $0 { line } else { nil } }
    }

    @Test("A prompt that doesn't end its line gets a %c, keeping the rest", arguments: [
        ("[%h/%Hhp %Xtnl] > ", "[%h/%Hhp %Xtnl] >%c"),
        ("%hhp>", "%hhp>%c"),
        ("@G%hhp@w>@w", "@G%hhp@w>%c"),
        ("%hhp> @x123 @W", "%hhp>%c"),
        ("me@@w", "me@@w%c"),
        ("%c%hhp>", "%c%hhp>%c"),
        // A space after the line break would start every following line.
        ("%hhp>%c ", "%hhp>%c"),
        ("%hhp>%c @w", "%hhp>%c")
    ])
    func fixes(prompt: String, expected: String) {
        #expect(PromptFixer.endingItsLine(prompt) == expected)
    }

    @Test("A prompt that ends its line, or is empty, is left alone", arguments: [
        "%hhp>%c", "%hhp>%c@w", "%hhp> %c@x12@w", "", "   ", "@w"
    ])
    func leavesAlone(prompt: String) {
        #expect(PromptFixer.endingItsLine(prompt) == nil)
    }

    @Test("Asks for the prompts once, when the character is in the game")
    func asksOnEntry() {
        var plugin = PromptFixer()
        #expect(plugin.onGMCP(package: "char.status", json: #"{"state": 2}"#).isEmpty)
        #expect(plugin
            .onGMCP(package: "char.status", json: #"{"state": 3}"#) == [.sendGMCP("request prompt")])
        #expect(plugin.onGMCP(package: "char.status", json: #"{"state": 8}"#).isEmpty)
        // A new connection asks again.
        _ = plugin.connect()
        #expect(plugin
            .onGMCP(package: "char.status", json: #"{"state": 8}"#) == [.sendGMCP("request prompt")])
    }

    @Test("Fixes both prompts, and says so")
    func fixesBoth() {
        var plugin = PromptFixer()
        let effects = plugin.onGMCP(package: "char.prompts", json: prompts("%hhp>", "%hhp %b>"))
        #expect(sent(effects) == ["prompt %hhp>%c", "bprompt %hhp %b>%c"])
        let notes = effects.filter { if case .note = $0 { true } else { false } }
        #expect(notes.count == 2)
    }

    @Test("Right already: sends nothing, says nothing")
    func nothingToDo() {
        var plugin = PromptFixer()
        #expect(plugin.onGMCP(package: "char.prompts", json: prompts("%hhp>%c", "%hhp>%c@w")).isEmpty)
        #expect(plugin.onGMCP(package: "char.prompts", json: "not json").isEmpty)
        #expect(plugin.onGMCP(package: "char.prompts", json: "{}").isEmpty)
    }

    @Test("A prompt changed later is looked at again")
    func watchesChanges() {
        var plugin = PromptFixer()
        for text in ["Prompt set to: %hhp>", "Battle prompt set to %hhp>"] {
            #expect(plugin.onLine(Line(id: LineID(0), text: text)).effects == [.sendGMCP("request prompt")])
            // Not twice while the first question is open.
            #expect(plugin.onLine(Line(id: LineID(0), text: text)).effects.isEmpty)
            _ = plugin.onGMCP(package: "char.prompts", json: prompts("%hhp>%c"))
        }
        #expect(plugin.onLine(Line(id: LineID(0), text: "You say 'Prompt set to: x'")).effects.isEmpty)
    }

    @Test("A game that doesn't keep the change isn't asked for ever")
    func neverLoops() {
        var plugin = PromptFixer()
        #expect(!plugin.onGMCP(package: "char.prompts", json: prompts("%hhp>")).isEmpty)
        #expect(plugin.onGMCP(package: "char.prompts", json: prompts("%hhp>")).isEmpty)
    }

    @Test("Too long to change: explains, and sends nothing")
    func tooLong() {
        var plugin = PromptFixer()
        let long = String(repeating: "x", count: 79)
        let effects = plugin.onGMCP(package: "char.prompts", json: prompts(long))
        #expect(sent(effects).isEmpty)
        #expect(effects.count == 1)
        // Colour codes don't count.
        let coloured = String(repeating: "@Gx", count: 70)
        #expect(sent(plugin.onGMCP(package: "char.prompts", json: prompts(coloured))).count == 1)
    }

    @Test("A semicolon in the prompt stays in it")
    func semicolon() {
        var plugin = PromptFixer()
        let line = sent(plugin.onGMCP(package: "char.prompts", json: prompts("%hhp;%mmn>"))).first
        #expect(CommandStack.split(line ?? "") == ["prompt %hhp;%mmn>%c"])
    }
}

/// The recording that found #128, in miniature: a game that writes its prompt,
/// then each answer after it, and a plugin waiting for an answer at the start
/// of a line, as dinv does.
@Suite("Prompt Fixer — a new character's prompt, end to end", .serialized)
struct PromptFixerSessionTests {
    private let plugin = """
    <muclient>
    <plugin id="com.test.marker" name="Marker"/>
    <triggers>
    <trigger enabled="y" regexp="y" match="^{ DINV fence 7 }$" send_to="12">
    <send>SendNoEcho("marker seen")</send></trigger>
    </triggers>
    </muclient>
    """

    /// Play the game: it draws its prompt as set, keeps a changed one, and
    /// answers the marker straight after the prompt, as Aardwolf does. True
    /// when the plugin saw the marker.
    private func markerIsSeen(fixer: Bool) async throws -> Bool {
        let engine = try ScriptEngine()
        try await engine.loadPlugin(MUSHclientPluginLoader.parse(xml: plugin))
        let conn = InMemoryConnection()
        let session = SessionController(scriptEngine: engine, makeConnection: { conn })
        if fixer { await session.registerNativePlugin(PromptFixer()) }
        try await session.connect(to: .init(host: "test.invalid", port: 23))

        func gmcp(_ text: String) {
            conn.injectInbound([255, 250, 201] + Array(text.utf8) + [255, 240])
        }
        var prompt = "[%h/%Hhp] > "
        conn.injectInbound([255, 251, 201]) // WILL GMCP
        gmcp(#"char.status { "state": 3 }"#)
        if fixer {
            try await waitUntil {
                conn.sentBytes.contains { String(decoding: $0, as: UTF8.self).contains("request prompt") }
            }
            gmcp(#"char.prompts { "main": "\#(prompt)", "battle": "" }"#)
            try await waitUntil { conn.sentLines.contains { $0.hasPrefix("prompt ") } }
            let line = try #require(conn.sentLines.last { $0.hasPrefix("prompt ") })
            prompt = String(line.dropFirst("prompt ".count))
        }
        let drawn = prompt.replacingOccurrences(of: "%h/%H", with: "160/160")
            .replacingOccurrences(of: "%c", with: "\n\r")
        conn.injectInbound(Array((drawn + "{ DINV fence 7 }\n\r\n\r" + drawn).utf8))
        try? await waitUntil(.seconds(fixer ? 10 : 1)) { conn.sentLines.contains("marker seen") }
        let seen = conn.sentLines.contains("marker seen")
        await session.disconnect()
        return seen
    }

    private func waitUntil(
        _ limit: Duration = .seconds(10), _ condition: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: limit)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw CancellationError() }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Without it, the marker sticks to the prompt and is missed")
    func missedWithout() async throws {
        #expect(try await !markerIsSeen(fixer: false))
    }

    @Test("With it, the prompt ends its line and the marker is seen")
    func seenWith() async throws {
        #expect(try await markerIsSeen(fixer: true))
    }
}
