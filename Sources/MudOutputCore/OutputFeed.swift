import Foundation
import MudCore

/// Render coalescing (ARCHITECTURE.md §6.3 / **D-01**): scrollback events
/// accumulate in an inbox and are drained once per frame, so a burst of 100
/// inbound lines arriving in 100 ms produces ≈6 layout passes, not 100.
///
/// Extracted from `RenderCoordinator` (#108) so both output views share it.
/// The load-bearing detail is that the store's stream drains OFF the main
/// actor (`Task.detached`) into a thread-safe inbox. A plain `Task {}` started
/// from main-actor code inherits that isolation, so its `for await` runs on
/// the main actor and interleaves with the frame ticker — flushing one event
/// per frame (the line-by-line resume trickle, #42/#65). Detached, a burst
/// (resume seeding via `appendBatch`) lands in the inbox at memory speed and
/// the next frame drains the whole thing in one flush.
///
/// Frame ticker: a `Task` loop sleeping for one frame between flushes.
/// Phase 1 chose this over a display link for simplicity; a true display-link
/// integration is a later refinement only if profiling shows it matters.
@MainActor
public final class OutputFeed {
    private let inbox = EventInbox()
    private let frameInterval: Duration
    private var subscriptionTask: Task<Void, Never>?
    private var frameTask: Task<Void, Never>?

    public init(frameInterval: Duration = .milliseconds(16)) {
        self.frameInterval = frameInterval
    }

    nonisolated deinit {
        subscriptionTask?.cancel()
        frameTask?.cancel()
    }

    /// Drop any events not yet drained.
    public func clear() {
        inbox.clear()
    }

    /// Start draining `stream` into the inbox and calling `onFrame` once per
    /// frame. The caller obtains `stream` from
    /// `ScrollbackStore.eventsWithSnapshot()` and renders the snapshot first;
    /// events yielded meanwhile wait in the stream, so none are missed.
    /// `onFrame` should capture its owner weakly.
    public func start(
        stream: AsyncStream<ScrollbackEvent>,
        onFrame: @escaping @MainActor () -> Void
    ) {
        let inbox = inbox
        subscriptionTask = Task.detached {
            for await event in stream {
                inbox.push(event)
            }
        }
        let interval = frameInterval
        frameTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                onFrame()
            }
        }
    }

    /// Stop the frame ticker and cancel the stream's drain. Safe to call when
    /// already stopped.
    public func stop() {
        subscriptionTask?.cancel()
        subscriptionTask = nil
        frameTask?.cancel()
        frameTask = nil
    }

    /// Take every event received since the last drain, in arrival order.
    public func drain() -> [ScrollbackEvent] {
        inbox.drain()
    }
}
