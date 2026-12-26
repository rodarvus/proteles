import Foundation

/// What happens to a session when the app leaves the screen and comes back
/// (iOS, I2, #96; design in `docs/plans/I2_SESSION_LIFECYCLE_PROPOSAL.md`).
///
/// iOS gives an app about 30 seconds after it leaves the screen, then
/// suspends it. This value decides; the app applies its ``Action``s: start
/// and end the background grace, pause and resume reconnecting, probe the link
/// on return, drop a dead one, show the "you were away" banner, notify on a
/// drop, and note each step in the transcript. Pure and clock-free (every
/// input carries its time), so every path is unit-tested without a device.
public struct SessionLifecycle: Sendable {
    public enum Action: Sendable, Equatable {
        /// Ask iOS for background time (the grace).
        case beginGrace
        /// Give the background time back.
        case endGrace
        /// No reconnect while out of sight; a drop waits for the return.
        case pauseReconnect
        /// Allow reconnecting again, running any that waited.
        case resumeReconnect
        /// Refresh the resume breadcrumb, so a relaunch after iOS kills the
        /// app finds it recent.
        case writeResumeToken
        /// Post the "disconnected" local notification.
        case notifyDisconnected
        /// Ask for notification permission (once; see
        /// ``returned(at:)``).
        case requestNotificationPermission
        /// Check the link answers; report back with ``probeFinished(alive:)``.
        case probe
        /// Close a link that is open but dead, so reconnect runs.
        case dropLink(reason: String)
        /// Go back to the worlds: the player ended the session and left.
        case showWorlds
        /// Show the "you were away" banner.
        case banner(String)
        /// Write a transcript note.
        case note(String)
    }

    /// Under this, returning with the link held shows no banner: a glance at
    /// another app isn't being "away".
    public static let quietReturn: TimeInterval = 10

    private var awaySince: Date?
    private var connectedWhenLeft = false
    private var droppedWhileAway = false
    private var graceActive = false
    private var awaitingProbe = false
    /// Set while a reconnect after a return is running: how long the user
    /// was away, and whether the link had dropped while they were.
    private var awaitingReconnect: (away: TimeInterval, dropped: Bool)?
    private var awayForProbe: TimeInterval = 0
    private var askedNotificationPermission: Bool

    /// `askedNotificationPermission`: whether the app already asked (it
    /// persists this), so the ask happens once.
    public init(askedNotificationPermission: Bool) {
        self.askedNotificationPermission = askedNotificationPermission
    }

    /// Whether the app is out of sight.
    public var isAway: Bool {
        awaySince != nil
    }

    // MARK: - Inputs

    /// The app left the screen (scene phase `background`; on an iPad that's
    /// also what ⌘Q does). `endedByPlayer`: the session isn't connected
    /// because they quit or disconnected, so there's nothing to come back to
    /// but the worlds. A dropped link keeps its output on screen.
    public mutating func left(at now: Date, connected: Bool, endedByPlayer: Bool = false) -> [Action] {
        guard awaySince == nil else { return [] }
        awaySince = now
        connectedWhenLeft = connected
        droppedWhileAway = false
        awaitingProbe = false
        awaitingReconnect = nil
        guard connected else {
            return [.pauseReconnect, .note("lifecycle: left the app (not connected)")]
                + (endedByPlayer ? [.showWorlds] : [])
        }
        graceActive = true
        return [
            .beginGrace,
            .pauseReconnect,
            .writeResumeToken,
            .note("lifecycle: left the app; background grace started")
        ]
    }

    /// The session's link went up or down. `endedByPlayer`: down because a
    /// `quit` typed just before leaving went through.
    public mutating func linkChanged(connected: Bool, endedByPlayer: Bool = false) -> [Action] {
        if awaySince != nil {
            guard !connected, connectedWhenLeft, !droppedWhileAway else { return [] }
            if endedByPlayer {
                connectedWhenLeft = false
                defer { graceActive = false }
                return (graceActive ? [.endGrace] : [])
                    + [.showWorlds, .note("lifecycle: session ended by the player while away")]
            }
            droppedWhileAway = true
            var actions: [Action] = [.notifyDisconnected, .note("lifecycle: link dropped while away")]
            if graceActive {
                graceActive = false
                actions.insert(.endGrace, at: 0)
            }
            return actions
        }
        guard connected, let pending = awaitingReconnect else { return [] }
        awaitingReconnect = nil
        let text = pending.dropped
            ? "Disconnected while away — reconnected"
            : "Back after \(Self.describe(pending.away)) — reconnected"
        return [.banner(text), .note("lifecycle: reconnected after return")]
    }

    /// iOS is about to end the background time.
    public mutating func graceExpired() -> [Action] {
        guard graceActive else { return [] }
        graceActive = false
        return [.endGrace, .note("lifecycle: background grace ended; suspending with the link held")]
    }

    /// The app is back on screen (scene phase `active`). `linkUp` is whether
    /// the session still reports the link connected.
    public mutating func returned(at now: Date, linkUp: Bool) -> [Action] {
        guard let since = awaySince else { return [] }
        awaySince = nil
        let away = max(0, now.timeIntervalSince(since))
        var actions: [Action] = []
        if graceActive {
            graceActive = false
            actions.append(.endGrace)
        }
        actions.append(.note("lifecycle: back after \(Self.describe(away))"))
        actions.append(.resumeReconnect)
        guard connectedWhenLeft else { return actions }
        if !askedNotificationPermission {
            askedNotificationPermission = true
            actions.append(.requestNotificationPermission)
        }
        if droppedWhileAway || !linkUp {
            awaitingReconnect = (away, droppedWhileAway)
            actions.append(.banner(droppedWhileAway
                    ? "Disconnected while away — reconnecting…"
                    : "Back after \(Self.describe(away)) — reconnecting…"))
        } else {
            awaitingProbe = true
            awayForProbe = away
            actions.append(.probe)
        }
        return actions
    }

    /// The probe asked for by ``Action/probe`` finished.
    public mutating func probeFinished(alive: Bool) -> [Action] {
        guard awaitingProbe else { return [] }
        awaitingProbe = false
        let away = awayForProbe
        if alive {
            var actions: [Action] = [.note("lifecycle: link held")]
            if away >= Self.quietReturn {
                actions.insert(.banner("Back after \(Self.describe(away)) — connection held"), at: 0)
            }
            return actions
        }
        awaitingReconnect = (away, false)
        return [
            .dropLink(reason: "no answer after return"),
            .banner("Back after \(Self.describe(away)) — reconnecting…")
        ]
    }

    // MARK: - Formatting

    /// "40 s", "12 min", "2 h", "2 h 5 min".
    public static func describe(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}
