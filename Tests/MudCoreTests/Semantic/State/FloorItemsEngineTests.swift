import Foundation
@testable import MudCore
import Testing

/// Floor items through the engine's seams (S0b item 7, #84): a block is read
/// for the room `room.info` named, a saved name is stored and re-resolves
/// the floor, and a new connection reloads it.
@Suite("Floor items — engine seams", .serialized)
struct FloorItemsEngineTests {
    @Test("a block is read for the room; a name is saved, applied and reloaded")
    func endToEnd() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("floor-engine-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FloorKeywordOverrideStore(url: directory.appendingPathComponent("FloorKeywords.db"))

        let engine = try ScriptEngine()
        await engine.setKeywordSources(MobKeywordSources(overrides: nil, sndDatabase: nil))
        await engine.setFloorKeywordStore(store)
        _ = await engine.connectNativePlugins()
        _ = await engine.applyGMCP(
            package: "room.info",
            json: #"{ "num": 12721, "name": "r", "zone": "mesolar" }"#
        )
        for text in ["{roomobjs}", "(M) A strange contraption lies here.", "{/roomobjs}"] {
            _ = await engine.process(line: text)
        }
        let floor = try #require(await engine.actionableState.floorItems)
        #expect(floor.room == 12721)
        #expect(floor.items.first?.keyword == .init(keyword: "contraption", source: .guess))

        _ = await engine.setFloorKeywordOverride(
            "trap",
            for: "A strange contraption lies here.",
            area: "mesolar"
        )
        #expect(await engine.actionableState.floorItems?.items.first?.keyword == .init(
            keyword: "trap",
            source: .player
        ))
        #expect(store.load() == ["mesolar": ["a strange contraption lies here.": "trap"]])

        // A new connection forgets the floor and reloads the name.
        _ = await engine.connectNativePlugins()
        #expect(await engine.actionableState.floorItems == nil)
        #expect(await engine.actionableState.floorKeywords
            .overrides == ["mesolar": ["a strange contraption lies here.": "trap"]])
    }
}
