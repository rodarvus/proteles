import Foundation

/// Snapshot of the Aardwolf character state assembled from GMCP modules
/// (ARCHITECTURE.md §5.5). Each field holds the most recent decoded module, or
/// `nil` until one arrives.
public struct GMCPState: Sendable, Equatable {
    public var vitals: CharVitals?
    public var maxStats: CharMaxStats?
    public var stats: CharStats?
    public var status: CharStatus?
    public var worth: CharWorth?
    public var base: CharBase?
    public var room: RoomInfo?
    public var group: GroupInfo?
    /// Pending group invitations awaiting your accept/decline. Aardwolf sends
    /// these as plain text (no GMCP — see ``GroupInvite``), so they're parsed
    /// from lines and shown in the Group panel when you're not grouped, mirroring
    /// the reference `aard_group_monitor`'s "Pending Group Invitations" view.
    public var pendingInvites: [GroupInvite] = []
    /// When the most recent Aardwolf tick was witnessed (a `comm.tick` GMCP
    /// broadcast). `nil` until the first tick — "a tick must be witnessed
    /// before the next tick can be predicted" (cf. Aardwolf_Tick_Timer).
    public var lastTick: Date?

    public init() {}

    /// Aardwolf's nominal tick length. Fixed at 30s to match the reference
    /// `Aardwolf_Tick_Timer` (it does not measure the interval); each
    /// `comm.tick` re-anchors the countdown, so the readout self-corrects.
    public static let tickInterval: TimeInterval = 30

    /// Seconds until the next tick: `lastTick + interval - now`, matching the
    /// reference's `last_tick + tick_length - os.time()`. **Not** clamped — a
    /// late tick shows a brief negative until the next `comm.tick` resets the
    /// anchor (same as the reference's `%2i` formatting).
    public static func secondsToNextTick(
        lastTick: Date,
        now: Date = Date(),
        interval: TimeInterval = tickInterval
    ) -> Int {
        Int(lastTick.addingTimeInterval(interval).timeIntervalSince(now))
    }
}

/// Decodes incoming ``GMCPMessage``s into a typed ``GMCPState`` and
/// publishes snapshots to observers (the status bar, etc.).
///
/// Mirrors ``ScrollbackStore``'s pattern: an actor holding the source of
/// truth, with `subscribe()` returning an `AsyncStream` the UI bridges
/// into observable state. A failed decode leaves the prior state intact
/// (and is not broadcast), so a malformed payload never blanks the UI.
public actor GMCPStateStore {
    public private(set) var state = GMCPState()
    private var subscribers: [UUID: AsyncStream<GMCPState>.Continuation] = [:]

    public init() {}

    /// Apply one GMCP message. Returns true if it updated the state (a
    /// recognised package that decoded cleanly), in which case observers
    /// are notified.
    @discardableResult
    public func apply(_ message: GMCPMessage) -> Bool {
        let changed = state.apply(message)
        if changed { broadcast() }
        return changed
    }

    /// Apply one GMCP message and return the state as it now stands, changed
    /// or not. The session hands this to the script engine, so the
    /// actionable-state model names the store's own decode rather than
    /// decoding the packet again (S0b item 3, D-129).
    public func applyReturningState(_ message: GMCPMessage) -> GMCPState {
        apply(message)
        return state
    }

    /// Set (or clear) the witnessed-tick anchor and notify observers. Driven by
    /// the native `TickTimer` plugin's `comm.tick` handling (via the
    /// `updateTick` effect) rather than `apply`, so the plugin's enabled flag
    /// gates it — see ``GMCPState/secondsToNextTick``.
    public func setLastTick(_ date: Date?) {
        guard state.lastTick != date else { return }
        state.lastTick = date
        broadcast()
    }

    /// Subscribe to state snapshots. The current snapshot is delivered
    /// immediately, then each subsequent change. Cancel iteration to
    /// unsubscribe.
    public func subscribe() -> AsyncStream<GMCPState> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<GMCPState>.makeStream(
            bufferingPolicy: .unbounded
        )
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        continuation.yield(state)
        return stream
    }

    /// Clear all state (e.g. on a fresh connection) and notify observers.
    public func reset() {
        state = GMCPState()
        broadcast()
    }

    /// Apply a parsed group-invite event — add a pending invitation or remove
    /// one — and notify observers if it changed anything. Driven by
    /// ``SessionController``'s line parsing, since Aardwolf has no GMCP for
    /// invites. Matching is case-insensitive on the inviter; a fresh invite from
    /// the same player replaces the old entry (a re-invite to a renamed group).
    public func applyInviteEvent(_ event: GroupInviteEvent) {
        let before = state.pendingInvites
        switch event {
        case .invited(let inviter, let groupName):
            removeInvite(from: inviter)
            state.pendingInvites.append(GroupInvite(inviter: inviter, groupName: groupName))
        case .cancelled(let inviter):
            removeInvite(from: inviter)
        }
        if state.pendingInvites != before { broadcast() }
    }

    private func removeInvite(from inviter: String) {
        state.pendingInvites.removeAll { $0.inviter.caseInsensitiveCompare(inviter) == .orderedSame }
    }

    // MARK: - Private

    private func broadcast() {
        for continuation in subscribers.values {
            continuation.yield(state)
        }
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
    }
}
