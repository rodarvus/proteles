import Foundation
@testable import MudCore
import Testing

/// The session hands the state model what the owners hold (S0b item 3,
/// D-129): `GMCPStateStore`'s decode of each packet and, with `room.info`,
/// the Mapper's custom exits for that room. Through the real
/// `SessionController`, `GMCPStateStore` and `Mapper`.
@Suite("SessionController — owned state for the model", .serialized)
struct OwnedStateSessionTests {
    private let start = #"{"num":1,"name":"South End","zone":"z","exits":{"n":2}}"#

    @Test("the model holds the store's state and the Mapper's custom exits for the room")
    func handsIn() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("owned-state-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: url) }
        let mapper = try Mapper(store: MapperStore(url: url))
        for json in [#"{"num":3,"name":"Far","zone":"z","exits":{}}"#, start] {
            _ = await mapper.ingest(package: "room.info", json: json)
        }
        _ = await mapper.handleCommand("mapper fullcexit {enter portal} 1 3 0")

        let engine = try ScriptEngine()
        let controller = SessionController(scriptEngine: engine, makeConnection: { InMemoryConnection() })
        await controller.attachMapper(mapper)
        try await controller.connect(to: .init(host: "test.invalid", port: 23))
        defer { Task { await controller.disconnect() } }

        await controller.dispatchGMCP(GMCPMessage(package: "room.info", json: start))
        await controller.dispatchGMCP(GMCPMessage(
            package: "char.vitals",
            json: #"{"hp":5,"mana":6,"moves":7}"#
        ))

        let state = await engine.actionableState
        #expect(await state.gmcp == controller.gmcpState.state)
        #expect(state.room?.num == 1)
        #expect(state.vitals?.current == CharVitals(hp: 5, mana: 6, moves: 7))
        let exits = try #require(state.exits)
        #expect(exits.exits.map(\.command) == ["north", "enter portal"])
        #expect(exits.exits.last?.destination == .mapped("3"))
        // Only the session's hand-in carries the Mapper's exits: without it
        // the model would have no custom exit and no answer.
        #expect(exits.mapperAnswered)
    }
}
