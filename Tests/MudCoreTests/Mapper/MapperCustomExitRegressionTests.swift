import Foundation
@testable import MudCore
import Testing

@Suite("Mapper custom exit regressions")
struct MapperCustomExitRegressionTests {
    private func seeded() throws -> (Mapper, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mapper-cexit-regression-\(UUID().uuidString).db")
        let mapper = try Mapper(store: MapperStore(url: url))
        return (mapper, url)
    }

    private func seed(_ mapper: Mapper) async {
        _ = await mapper.ingest(
            package: "room.info",
            json: #"{"num":3,"name":"North End","zone":"z","exits":{}}"#
        )
        _ = await mapper.ingest(
            package: "room.info",
            json: #"{"num":2,"name":"Middle","zone":"z","exits":{"n":3}}"#
        )
        _ = await mapper.ingest(
            package: "room.info",
            json: #"{"num":1,"name":"South End","zone":"z","exits":{"n":2}}"#
        )
    }

    @Test("a multi-step cexit records the room it ends in, not an intermediate one")
    func multiStepCexitCapturesFinalRoom() async throws {
        let (mapper, url) = try seeded()
        defer { try? FileManager.default.removeItem(at: url) }
        await seed(mapper) // current room = 1
        // A maze helper behind the cexit probes a wrong room, comes back, then
        // reaches the real destination (recording: Wuroth, 2026-11-21, fortress
        // 31850 `mh fortress_east` probed 31849 before solving to 31854).
        _ = await mapper.handleCommand("mapper cexit mh maze")
        for (num, name) in [(2, "Wrong Probe"), (1, "South End"), (3, "Solved")] {
            _ = await mapper.ingest(
                package: "room.info",
                json: #"{"num":\#(num),"name":"\#(name)","zone":"z","exits":{}}"#
            )
        }

        let stream = await mapper.subscribeNotes()
        await mapper.finalizeCexit(generation: 1)
        var iterator = stream.makeAsyncIterator()
        let confirmation = await iterator.next()
        #expect(confirmation?.contains("(mh maze) -> 3") == true)
        #expect(await mapper.graph.rooms["1"]?.exits["mh maze"]?.to == "3")
    }

    @Test("a cexit that ends back where it started still fails")
    func cexitEndingAtStartFails() async throws {
        let (mapper, url) = try seeded()
        defer { try? FileManager.default.removeItem(at: url) }
        await seed(mapper) // current room = 1
        _ = await mapper.handleCommand("mapper cexit mh maze")
        for (num, name) in [(2, "Wrong Probe"), (1, "South End")] {
            _ = await mapper.ingest(
                package: "room.info",
                json: #"{"num":\#(num),"name":"\#(name)","zone":"z","exits":{"n":2}}"#
            )
        }

        let stream = await mapper.subscribeNotes()
        await mapper.finalizeCexit(generation: 1)
        var iterator = stream.makeAsyncIterator()
        let result = await iterator.next()
        #expect(result?.contains("CEXIT FAILED") == true)
        #expect(await mapper.graph.rooms["1"]?.exits["mh maze"] == nil)
    }

    @Test("a mapper walk started during the cexit wait does not move the destination")
    func walkDuringCexitWaitKeepsLanding() async throws {
        let (mapper, url) = try seeded()
        defer { try? FileManager.default.removeItem(at: url) }
        await seed(mapper) // current room = 1
        _ = await mapper.handleCommand("mapper cexit say answer;say key")

        _ = await mapper.ingest(
            package: "room.info",
            json: #"{"num":2,"name":"First Landing","zone":"z","exits":{"n":3}}"#
        )
        // Automation resumes walking (a mapper goto) before the confirmation
        // delay fires; that walk's movement is not part of the custom exit.
        _ = await mapper.handleCommand("mapper goto 3")
        _ = await mapper.ingest(
            package: "room.info",
            json: #"{"num":3,"name":"Later Room","zone":"z","exits":{}}"#
        )

        let stream = await mapper.subscribeNotes()
        await mapper.finalizeCexit(generation: 1)
        var iterator = stream.makeAsyncIterator()
        let confirmation = await iterator.next()
        #expect(confirmation?.contains("(say answer;say key) -> 2") == true)
        #expect(await mapper.graph.rooms["1"]?.exits["say answer;say key"]?.to == "2")
    }
}
