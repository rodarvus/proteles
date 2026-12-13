import Foundation
@testable import MudAppCore
import MudOutputCore
import Testing

/// The slow-frame `render:` note, moved from the macOS app into MudAppCore
/// (I3, #97) with its thresholds unchanged.
@Suite("PerformanceDiagnostics")
struct PerformanceDiagnosticsTests {
    private func stats(flushMS: Int, latency: TimeInterval) -> RenderFrameStats {
        RenderFrameStats(
            flushDuration: .milliseconds(flushMS),
            appendedLines: 8,
            maxArrivalLatency: latency,
            documentLines: 663,
            documentUTF16Length: 40071
        )
    }

    @Test("A frame inside both budgets writes nothing")
    func quietFrame() {
        #expect(PerformanceDiagnostics.slowFrameNote(stats(flushMS: 12, latency: 0.12)) == nil)
    }

    @Test("Over 12 ms of flush, or 120 ms arrival→paint, writes the macOS note")
    func slowFrames() {
        #expect(PerformanceDiagnostics.slowFrameNote(stats(flushMS: 13, latency: 0.01))
            == "render: 8 line(s) flush 13ms arrival→paint 10ms doc 663 lines/40071 u16")
        #expect(PerformanceDiagnostics.slowFrameNote(stats(flushMS: 9, latency: 1.391))
            == "render: 8 line(s) flush 9ms arrival→paint 1391ms doc 663 lines/40071 u16")
    }
}
