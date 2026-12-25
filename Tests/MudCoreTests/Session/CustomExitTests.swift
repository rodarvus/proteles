import Foundation
@testable import MudCore
import Testing

/// Taking a custom exit from the iOS row (#115, D-147), on the wire.
@Suite("SessionController — custom exits", .serialized)
struct CustomExitTests {
    private actor Wire {
        private var bytes: [UInt8] = []

        func append(_ chunk: [UInt8]) {
            bytes += chunk
        }

        /// The lines received, once `line` is among them, or after 5 s.
        func lines(until line: String) async -> [String] {
            for _ in 0..<250 {
                if lines.contains(line) { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return lines
        }

        private var lines: [String] {
            String(decoding: bytes, as: UTF8.self).components(separatedBy: "\r\n")
        }
    }

    /// The lines sent for `command`, up to the one that ends it. The peer
    /// echoes `marker` back, to release a wait.
    private func sent(
        _ command: String, until last: String, echoing marker: String? = nil
    ) async throws -> [String] {
        let listener = LoopbackListener()
        let port = try await listener.start()
        let wire = Wire()
        let drain = Task { for await chunk in listener.received {
            await wire.append(chunk)
        } }
        let session = try SessionController(scriptEngine: ScriptEngine())
        try await session.connect(to: .init(host: "127.0.0.1", port: port))
        await listener.waitForConnection()
        try await session.takeCustomExit(command)
        if let marker {
            _ = await wire.lines(until: "echo \(marker)")
            try await listener.send(Array("\(marker)\r\n".utf8))
        }
        let lines = await wire.lines(until: last)
        await session.disconnect()
        await listener.stop()
        drain.cancel()
        return lines
    }

    @Test("A stacked exit goes out as separate commands")
    func stacked() async throws {
        let lines = try await sent("sleep bed;stand", until: "stand")
        #expect(lines.contains("sleep bed"))
        #expect(lines.contains("stand"))
    }

    @Test("A `wait(N)` pauses the walk and never reaches the game")
    func waits() async throws {
        let lines = try await sent(
            "board;wait(0.1);disembark", until: "disembark", echoing: "{mapper_wait}wait(0.1)"
        )
        #expect(lines.contains("board"))
        #expect(lines.contains("disembark"))
        #expect(!lines.contains("wait(0.1)"))
    }

    @Test("Asking for a custom exit's name hides the answer and returns it")
    func naming() async throws {
        let listener = LoopbackListener()
        let port = try await listener.start()
        let wire = Wire()
        let drain = Task { for await chunk in listener.received {
            await wire.append(chunk)
        } }
        let store = ScrollbackStore()
        let session = try SessionController(scrollbackStore: store, scriptEngine: ScriptEngine())
        try await session.connect(to: .init(host: "127.0.0.1", port: port))
        await listener.waitForConnection()
        // Not in the game yet (the login prompt would take it as a name).
        #expect(await session.nameCustomExits().isEmpty)

        await session.pretendInGame()
        async let answer = session.nameCustomExits()
        #expect(await wire.lines(until: "echo { exits }").contains("exits"))
        try await listener.send(Array("""
        Obvious exits from [ North of the Grand Plaza ]:\r
         North          : Whitewind Avenue\r
         Custom         : Tinkers' Guild: Second Floor\r
                          Name:  Bucket                  \r
        { exits }\r
        After.\r

        """.utf8))
        #expect(await answer == [
            NamedCustomExit(command: "bucket", destination: "Tinkers' Guild: Second Floor")
        ])
        for _ in 0..<250 where await !store.snapshot().contains(where: { $0.text == "After." }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let shown = await store.snapshot().map(\.text)
        #expect(shown.contains("After."))
        #expect(!shown
            .contains { $0.contains("Custom") || $0.contains("Bucket") || $0.contains("{ exits }") })
        await session.disconnect()
        await listener.stop()
        drain.cancel()
    }

    @Test("Unconnected, it fails rather than pacing a walk nowhere")
    func unconnected() async {
        let session = SessionController()
        await #expect(throws: SessionController.SessionError.self) {
            try await session.takeCustomExit("board;wait(1);disembark")
        }
    }
}

private extension SessionController {
    func pretendInGame() {
        seenCharInGame = true
    }
}
