import Foundation
import MudCore
@testable import MudOutputCore
import Testing

@Suite("OutputFeed")
@MainActor
struct OutputFeedTests {
    @Test("A burst lands in the inbox and drains in arrival order")
    func burstDrainsInOrder() async throws {
        let feed = OutputFeed(frameInterval: .milliseconds(5))
        let (stream, continuation) = AsyncStream.makeStream(of: ScrollbackEvent.self)
        var drained: [ScrollbackEvent] = []
        feed.start(stream: stream) {}

        for index in 0..<200 {
            continuation.yield(.evicted(LineID(UInt64(index))))
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while drained.count < 200, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
            drained += feed.drain()
        }
        feed.stop()

        #expect(drained == (0..<200).map { .evicted(LineID(UInt64($0))) })
    }

    @Test("The frame ticker calls back, and stops when stopped")
    func frameTicker() async throws {
        let feed = OutputFeed(frameInterval: .milliseconds(2))
        let (stream, _) = AsyncStream.makeStream(of: ScrollbackEvent.self)
        var frames = 0
        feed.start(stream: stream) { frames += 1 }

        let deadline = ContinuousClock.now + .seconds(5)
        while frames < 3, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(frames >= 3)

        feed.stop()
        try await Task.sleep(for: .milliseconds(10))
        let afterStop = frames
        try await Task.sleep(for: .milliseconds(30))
        #expect(frames == afterStop)
    }
}
