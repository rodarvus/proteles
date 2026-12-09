import Foundation
@testable import MudCore
import Testing

/// #87's measurement (`docs/plans/TAG_SETUP_PROPOSAL.md` §7): the feed setup
/// adds a check to the SESSION's line path (`appendLineThroughScripts`), which
/// B6 (`ScriptEngine.process`) never reaches. B11 times that whole path per
/// line over the largest recorded session, with no feed-setup window open: the
/// cost every line pays. It's self-contained so the same file runs on a
/// control commit. NOT part of the normal suite:
///
///     PROTELES_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter SessionLinePerformanceBench
@Suite(
    "PerformanceBench — session line path (#87)",
    .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["PROTELES_BENCH"] == "1")
)
struct SessionLinePerformanceBenchTests {
    @Test("B11: SessionController.appendLineThroughScripts per line over a real session")
    func b11SessionLinePath() async throws {
        let lines = try Self.largestRecordingLines()
        try #require(!lines.isEmpty, "no recordings to replay")
        let sample = Array(lines.prefix(150_000))
        let conn = InMemoryConnection()
        let controller = try SessionController(scriptEngine: ScriptEngine(), makeConnection: { conn })
        try await controller.connect(to: .init(host: "test.invalid", port: 23))
        defer { Task { await controller.disconnect() } }
        for line in sample.prefix(2000) {
            _ = await controller.appendLineThroughScripts(line)
        }
        let passes = 2
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0..<passes {
            for line in sample {
                _ = await controller.appendLineThroughScripts(line)
            }
        }
        let perLine = (clock.now - start) / (passes * sample.count)
        print("BENCH B11: \(sample.count) lines × \(passes) passes, \(perLine) per line")
    }

    private static func largestRecordingLines() throws -> [Line] {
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
        return try replayer.replay(into: &pipeline).lines
    }
}
