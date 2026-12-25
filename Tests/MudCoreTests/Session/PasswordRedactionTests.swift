import Foundation
@testable import MudCore
import Testing

/// Passwords never reach recordings, the on-screen echo or the saved
/// scrollback in plain text: neither one typed at the game's password prompt
/// (echo off) nor one given as a command's argument (`classchange`).
@Suite("Password redaction", .serialized)
struct PasswordRedactionTests {
    // MARK: - The pure masking

    @Test("classchange's password argument is masked, the rest kept")
    func masksClasschange() {
        #expect(SensitiveCommands.masked("classchange hunter2 enchanter eldar")
            == "classchange <redacted> enchanter eldar")
        #expect(SensitiveCommands.masked("ClassChange  hunter2 ninja centaur nomastery")
            == "ClassChange  <redacted> ninja centaur nomastery")
        #expect(SensitiveCommands.masked("classc hunter2 bandit diva") == "classc <redacted> bandit diva")
    }

    @Test("Changing or confirming a password masks every password in it", arguments: [
        ("password hunter2 hunter3", "password <redacted> <redacted>"),
        ("pass hunter2 hunter3", "pass <redacted> <redacted>"),
        ("password 'hun ter' \"hun ter3\"", "password <redacted> <redacted>"),
        ("password hunter2", "password <redacted>"),
        ("delete hunter2", "delete <redacted>"),
        ("  Delete  hunter2", "  Delete  <redacted>")
    ])
    func masksPasswordCommands(command: String, expected: String) {
        #expect(SensitiveCommands.masked(command) == expected)
    }

    @Test("The same commands without a password are left alone", arguments: [
        "password", "delete", "delete ", "passage", "deleted scene"
    ])
    func leavesBareCommands(command: String) {
        #expect(SensitiveCommands.masked(command) == nil)
    }

    @Test("A quoted password is masked with its quotes")
    func masksQuoted() {
        #expect(SensitiveCommands.masked("classchange 'hunter2' avenger elf")
            == "classchange <redacted> avenger elf")
        #expect(SensitiveCommands.masked("classchange \"hun ter\" avenger elf")
            == "classchange <redacted> avenger elf")
    }

    @Test("Other commands, short prefixes and a bare classchange are left alone")
    func leavesOthers() {
        #expect(SensitiveCommands.masked("class") == nil)
        #expect(SensitiveCommands.masked("classchange") == nil)
        #expect(SensitiveCommands.masked("say my classchange is tomorrow") == nil)
        #expect(SensitiveCommands.masked("look") == nil)
    }

    // MARK: - Through the session, into a real recording

    private struct Rig {
        let session: SessionController
        let connection: InMemoryConnection
        let url: URL
    }

    private func recordingSession() async throws -> Rig {
        let connection = InMemoryConnection()
        let session = SessionController(makeConnection: { connection })
        try await session.connect(to: .init(host: "test.invalid", port: 23))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("proteles-redaction-\(UUID().uuidString).jsonl")
        try await session.startRecording(to: url)
        return Rig(session: session, connection: connection, url: url)
    }

    private func transcript(_ rig: Rig) async throws -> String {
        await rig.session.stopRecording()
        await rig.session.disconnect()
        return try String(contentsOf: SessionTranscript.url(pairedWith: rig.url), encoding: .utf8)
    }

    /// Wait until the session has seen the server take over echo.
    private func waitForServerEcho(_ session: SessionController) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if await session.serverEcho { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("A password typed at the echo-off prompt is sent but recorded as <redacted>")
    func echoOffSendRedacted() async throws {
        let rig = try await recordingSession()
        rig.connection.injectInbound([255, 251, 1] + Array("Password: ".utf8)) // IAC WILL ECHO
        await waitForServerEcho(rig.session)

        try await rig.session.send("hunter2")

        let log = try await transcript(rig)
        #expect(rig.connection.sentLines.contains("hunter2"))
        #expect(!log.contains("hunter2"))
        #expect(log.contains("SEND  <redacted>"))
    }

    @Test("classchange is recorded and echoed with its password masked, and sent intact")
    func classchangeMasked() async throws {
        let rig = try await recordingSession()

        try await rig.session.send("classchange hunter2 enchanter eldar")

        let shown = await rig.session.scrollbackStore.snapshot().map(\.text)
        let log = try await transcript(rig)
        #expect(rig.connection.sentLines.contains("classchange hunter2 enchanter eldar"))
        #expect(!log.contains("hunter2"))
        #expect(log.contains("INPUT classchange <redacted> enchanter eldar"))
        #expect(log.contains("SEND  classchange <redacted> enchanter eldar"))
        #expect(!shown.contains { $0.contains("hunter2") })
        #expect(shown.contains("classchange <redacted> enchanter eldar"))
    }
}
