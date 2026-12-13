import MudAppCore
import MudCore
import MudOutputCore
import MudOutputView_macOS
import SwiftUI

/// Perf diagnostics: the shared instruments (MudAppCore's
/// `PerformanceDiagnostics`) wired to this window, plus the macOS-only
/// text-view health snapshots. Split from `ContentView.swift` for the
/// file-length budget (and because these are instruments, not UI).
extension ContentView {
    var fullAttributionTextHealthRecorder: ((TextViewHealthSnapshot) -> Void)? {
        guard performanceDiagnosticsMode == PerformanceProbe.Mode.full.rawValue else { return nil }
        return recordTextHealthSnapshot
    }

    /// Apply the diagnostics mode, with this window's text-view health notes
    /// plugged into the shared instruments.
    func syncPerformanceDiagnosticsMode(_ rawValue: String) {
        renderStats.clearTextHealth()
        let stats = renderStats
        diagnostics.contextNotes = { stats.textHealthNotes(context: $0) }
        diagnostics.pendingNotes = { stats.drainPendingTextHealthNotes() }
        diagnostics.syncMode(rawValue, session: session)
    }

    // The instruments themselves live in MudAppCore's `PerformanceDiagnostics`
    // (shared with iOS since I3, #97); these keep their old names here.

    func monitorMainThreadStalls() async {
        await diagnostics.monitorMainThreadStalls(session: session)
    }

    func performanceProbeLoop() async {
        await diagnostics.probeLoop(session: session)
    }

    func logSlowFrame(_ stats: RenderFrameStats) {
        diagnostics.noteFrame(stats, session: session)
    }

    func recordTextHealthSnapshot(_ snapshot: TextViewHealthSnapshot) {
        guard PerformanceProbe.shared.recordsAttribution else { return }
        renderStats.record(snapshot)
    }

    func renderHealthLoop() async {
        await diagnostics.renderHealthLoop(session: session)
    }
}

/// The text views' latest health snapshots, held by reference so
/// per-flush writes don't invalidate ``ContentView`` (the #64 lesson: never
/// put per-event data in root view state).
@MainActor
final class RenderStatsBox {
    private var latestTextHealth: [String: TextViewHealthSnapshot] = [:]
    private var pendingTextHealthNotes: [String] = []

    func record(_ snapshot: TextViewHealthSnapshot) {
        latestTextHealth[snapshot.surface] = snapshot
        let recordsImmediately = snapshot.reason.hasPrefix("tail-reconcile-")
            || snapshot.reason.hasPrefix("transition-")
            || snapshot.reason.hasPrefix("wheel-event ")
        if recordsImmediately {
            pendingTextHealthNotes.append(snapshot.transcriptNote())
        }
    }

    func clearTextHealth() {
        latestTextHealth.removeAll(keepingCapacity: true)
        pendingTextHealthNotes.removeAll(keepingCapacity: true)
    }

    func drainPendingTextHealthNotes() -> [String] {
        defer { pendingTextHealthNotes.removeAll(keepingCapacity: true) }
        return pendingTextHealthNotes
    }

    func textHealthNotes(context: String) -> [String] {
        latestTextHealth
            .keys
            .sorted()
            .compactMap { latestTextHealth[$0]?.transcriptNote(context: context) }
    }
}
