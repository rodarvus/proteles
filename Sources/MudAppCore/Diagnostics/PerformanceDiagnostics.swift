import Foundation
import MudCore
import MudOutputCore

/// The performance instruments both apps run (moved from the macOS
/// `ContentView+Diagnostics` for I3, #97, so iOS and macOS transcripts read
/// the same): the main-thread stall watchdog, the slow-frame `render:` note,
/// the drain of the probe's thresholded notes and summaries, and the periodic
/// `render-health:` note.
///
/// Platform extras plug in through two hooks (macOS: its text-view health
/// snapshots): ``contextNotes`` after a stall, a slow frame or the periodic
/// note, and ``pendingNotes`` drained with the probe's each second.
@MainActor
public final class PerformanceDiagnostics {
    /// The latest frame's stats, for the periodic health note.
    public private(set) var latest: RenderFrameStats?

    /// Notes to add after a stall, a slow frame or the periodic health note,
    /// given that moment's context (e.g. `"after-stall 120ms"`). Only asked
    /// in full attribution.
    public var contextNotes: (String) -> [String] = { _ in [] }

    /// Notes to drain each second with the probe's own.
    public var pendingNotes: () -> [String] = { [] }

    public init() {}

    /// Apply a diagnostics mode (the `performanceDiagnosticsMode` setting's
    /// raw value; unknown values mean stall notes only) and note it.
    public func syncMode(_ rawValue: String, session: SessionController) {
        let mode = PerformanceProbe.Mode(rawValue: rawValue) ?? .stallOnly
        PerformanceProbe.shared.setMode(mode)
        Task {
            await session.recordNote("performance diagnostics: \(mode.transcriptLabel)")
        }
    }

    /// A ~50ms MainActor heartbeat; a late wake means the UI thread was
    /// blocked that long, logged to the transcript so perf hitches are
    /// visible in a recording. Log when a wake overruns its budget by
    /// >80 ms. Cheap (one wake/50ms; logs only on a real stall).
    public func monitorMainThreadStalls(session: SessionController) async {
        let beat = Duration.milliseconds(50)
        let budget = beat / .milliseconds(1) / 1000 // seconds
        var last = Date()
        while !Task.isCancelled {
            try? await Task.sleep(for: beat)
            let now = Date()
            let overrun = now.timeIntervalSince(last) - budget
            last = now
            guard PerformanceProbe.shared.recordsStalls else { continue }
            if overrun > 0.08 {
                let blockedMS = Int(overrun * 1000)
                let note = PerformanceProbe.shared.stallNote(blockedMS: blockedMS, at: now)
                await session.recordNote(note)
                await recordContextNotes("after-stall \(blockedMS)ms", session: session)
            }
        }
    }

    /// Drain thresholded perf notes into the transcript. The probe never writes
    /// to the transcript directly, so transcript I/O can be measured without
    /// recursively producing a note per transcript write.
    public func probeLoop(session: SessionController) async {
        var nextSummary = Date().addingTimeInterval(30)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            for note in PerformanceProbe.shared.drainPendingNotes() {
                await session.recordNote(note)
            }
            for note in pendingNotes() {
                await session.recordNote(note)
            }
            let now = Date()
            guard now >= nextSummary else { continue }
            nextSummary = now.addingTimeInterval(30)
            if let summary = PerformanceProbe.shared.drainSummary(now: now) {
                await session.recordNote(PerformanceProbe.shared.format(summary))
            }
        }
    }

    /// Record one frame: always kept for the health note, and written as a
    /// `render:` note when it was slow (see ``slowFrameNote(_:)``) in full
    /// attribution.
    public func noteFrame(_ stats: RenderFrameStats, session: SessionController) {
        latest = stats
        guard PerformanceProbe.shared.recordsAttribution,
              let note = Self.slowFrameNote(stats)
        else { return }
        Task {
            await session.recordNote(note)
            await recordContextNotes("slow-render", session: session)
        }
    }

    /// The `render:` note for a frame that overran a 60 fps paint budget
    /// (>12 ms) *or* showed a high arrival→paint latency (>120 ms), so the
    /// transcript reveals jagged hitches without noise; nil otherwise. Since
    /// the 2026-06-12 hangs the note carries the live **document size** —
    /// the datum that separates "eviction broken in the field" (unbounded
    /// growth) from "fixed-size document degrading".
    public nonisolated static func slowFrameNote(_ stats: RenderFrameStats) -> String? {
        let flushMS = stats.flushDuration / .milliseconds(1)
        let latencyMS = stats.maxArrivalLatency * 1000
        guard flushMS > 12 || latencyMS > 120 else { return nil }
        return "render: \(stats.appendedLines) line(s) "
            + "flush \(Int(flushMS))ms arrival→paint \(Int(latencyMS))ms "
            + "doc \(stats.documentLines) lines/\(stats.documentUTF16Length) u16"
    }

    /// Every 10 minutes, one transcript line with the live document size —
    /// so a session whose flushes never cross the slow threshold still
    /// proves whether the rendered document stayed capped (#65 follow-up).
    public func renderHealthLoop(session: SessionController) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(600))
            guard PerformanceProbe.shared.recordsAttribution else { continue }
            guard let stats = latest else { continue }
            let flushMS = stats.flushDuration / .milliseconds(1)
            await session.recordNote(
                "render-health: doc \(stats.documentLines) lines/"
                    + "\(stats.documentUTF16Length) u16, last flush \(Int(flushMS))ms"
            )
            await recordContextNotes("periodic", session: session)
        }
    }

    private func recordContextNotes(_ context: String, session: SessionController) async {
        guard PerformanceProbe.shared.recordsAttribution else { return }
        for note in contextNotes(context) {
            await session.recordNote(note)
        }
    }
}

private extension PerformanceProbe.Mode {
    var transcriptLabel: String {
        switch self {
        case .off: "off"
        case .stallOnly: "stall notes only"
        case .full: "full attribution"
        }
    }
}

/// The setting for how much the instruments record.
public enum PerformanceDiagnosticsDefaults {
    public static let key = "performanceDiagnosticsMode"
    public static let defaultMode = PerformanceProbe.Mode.stallOnly.rawValue
}
