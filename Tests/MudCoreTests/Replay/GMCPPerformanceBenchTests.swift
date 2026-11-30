import Foundation
@testable import MudCore
import Testing

/// S0b item 3 (#84) — B7: the session's GMCP path per packet, the store's
/// decode then the engine with the three native plugins that decode these
/// packages (`docs/plans/S0B_ITEM3_PROPOSAL.md` §6). The control at
/// `25a1ecc1` ran the same loop with `apply` and no hand-in. The Mapper's
/// custom-exits call per `room.info` is not included (no mapper here).
@Suite("PerformanceBench — GMCP path (#84)", .serialized, .enabled(if: gmcpBenchEnabled))
struct GMCPPerformanceBenchTests {
    @Test("B7: store apply + ScriptEngine.applyGMCP per packet")
    func b7GMCPPerPacket() async throws {
        let messages = try largestRecordingGMCP()
        try #require(!messages.isEmpty, "no recordings to replay")
        let passes = 3
        var total = Duration.zero
        for _ in 0..<passes {
            let store = GMCPStateStore()
            let engine = try ScriptEngine()
            _ = await engine.registerNativePlugin(ConsiderFeature())
            _ = await engine.registerNativePlugin(VitalShortcuts())
            _ = await engine.registerNativePlugin(TextToSpeech(configURL: nil))
            let clock = ContinuousClock()
            let start = clock.now
            for message in messages {
                let owned = await OwnedState(gmcp: store.applyReturningState(message))
                _ = await engine.applyGMCP(package: message.package, json: message.json, owned: owned)
            }
            total += clock.now - start
        }
        let packages = Dictionary(grouping: messages) { $0.package.lowercased() }.mapValues(\.count)
        let top = packages.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \($0.value)" }
        print("BENCH B7: \(messages.count) packets × \(passes) passes (\(top.joined(separator: ", ")))")
        print("BENCH B7: \(total / (passes * messages.count)) per packet")
    }
}

private var gmcpBenchEnabled: Bool {
    ProcessInfo.processInfo.environment["PROTELES_BENCH"] != nil
}

private func largestRecordingGMCP() throws -> [GMCPMessage] {
    let recordings = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Documents/Proteles/Recordings")
    let jsonls = (try? FileManager.default.contentsOfDirectory(
        at: recordings, includingPropertiesForKeys: [.fileSizeKey]
    ))?.filter { $0.pathExtension == "jsonl" } ?? []
    let largest = jsonls.max { lhs, rhs in
        let left = (try? lhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let right = (try? rhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return left < right
    }
    guard let largest else { return [] }
    let replayer = try SessionReplayer(url: largest)
    var pipeline = LinePipeline()
    let output = try replayer.replay(into: &pipeline)
    print("BENCH: replayed \(largest.lastPathComponent): \(output.gmcp.count) GMCP packets")
    return output.gmcp
}
