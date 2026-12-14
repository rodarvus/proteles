import Foundation
@testable import MudCore
import Testing

/// The session publishes the game's echo state for the command field (I4,
/// #98), and a new connection starts with local echo, as telnet options reset
/// per connection.
@Suite("Echo state", .serialized)
struct EchoStateTests {
    private func next(_ iterator: inout AsyncStream<Bool>.AsyncIterator) async -> Bool? {
        await iterator.next()
    }

    @Test("WILL ECHO publishes true, WONT ECHO publishes false")
    func publishesChanges() async throws {
        let connection = InMemoryConnection()
        let session = SessionController(makeConnection: { connection })
        var states = session.echoStates.makeAsyncIterator()
        try await session.connect(to: .init(host: "test.invalid", port: 23))

        connection.injectInbound([255, 251, 1] + Array("Password: ".utf8)) // IAC WILL ECHO
        #expect(await next(&states) == true)
        #expect(session.isServerEchoing)
        connection.injectInbound([255, 252, 1] + Array("Welcome.\r\n".utf8)) // IAC WONT ECHO
        #expect(await next(&states) == false)
        #expect(!session.isServerEchoing)
        await session.disconnect()
    }

    @Test("A new connection starts with echo back on")
    func resetsOnConnect() async throws {
        let connection = InMemoryConnection()
        let session = SessionController(makeConnection: { connection })
        var states = session.echoStates.makeAsyncIterator()
        try await session.connect(to: .init(host: "test.invalid", port: 23))
        connection.injectInbound([255, 251, 1] + Array("Password: ".utf8))
        #expect(await next(&states) == true)
        await session.disconnect()

        try await session.connect(to: .init(host: "test.invalid", port: 23))
        #expect(await next(&states) == false)
        #expect(await session.serverEcho == false)
        await session.disconnect()
    }
}
