import Foundation
@testable import MudAppCore
import Testing

/// Leaving the app and coming back (I2, #96). Times are explicit, so no
/// clock or device is involved.
@Suite("SessionLifecycle")
struct SessionLifecycleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    private func banners(_ actions: [SessionLifecycle.Action]) -> [String] {
        actions.compactMap { if case .banner(let text) = $0 { text } else { nil } }
    }

    private func withoutNotes(_ actions: [SessionLifecycle.Action]) -> [SessionLifecycle.Action] {
        actions.filter { if case .note = $0 { false } else { true } }
    }

    @Test("Leaving while connected starts the grace, pauses reconnect, refreshes the breadcrumb")
    func leavingConnected() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        let actions = withoutNotes(life.left(at: start, connected: true))
        #expect(actions == [.beginGrace, .pauseReconnect, .writeResumeToken])
        #expect(life.isAway)
    }

    @Test("Leaving while not connected only pauses reconnect")
    func leavingDisconnected() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        #expect(withoutNotes(life.left(at: start, connected: false)) == [.pauseReconnect])
        let back = withoutNotes(life.returned(at: at(600), linkUp: false))
        #expect(back == [.resumeReconnect])
    }

    @Test("Leaving after ending the session yourself goes back to the worlds; after a drop it doesn't")
    func leavingAfterQuit() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        let ended = life.left(at: start, connected: false, endedByPlayer: true)
        #expect(withoutNotes(ended) == [.pauseReconnect, .showWorlds])
        #expect(withoutNotes(life.returned(at: at(60), linkUp: false)) == [.resumeReconnect])

        var dropped = SessionLifecycle(askedNotificationPermission: true)
        #expect(!dropped.left(at: start, connected: false).contains(.showWorlds))
    }

    @Test("A quit that goes through just after leaving: the worlds, and no word of a drop")
    func quitAsLeaving() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        _ = life.left(at: start, connected: true)
        let ended = withoutNotes(life.linkChanged(connected: false, endedByPlayer: true))
        #expect(ended == [.endGrace, .showWorlds])
        #expect(life.graceExpired().isEmpty)
        let back = life.returned(at: at(60), linkUp: false)
        #expect(withoutNotes(back) == [.resumeReconnect])
        #expect(banners(back).isEmpty)
    }

    @Test("A quick return with the link up probes, and a held link shows no banner")
    func quickReturnHeld() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        _ = life.left(at: start, connected: true)
        let back = withoutNotes(life.returned(at: at(5), linkUp: true))
        #expect(back == [.endGrace, .resumeReconnect, .probe])
        #expect(banners(life.probeFinished(alive: true)).isEmpty)
    }

    @Test("A longer return with the link held says so")
    func longReturnHeld() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        _ = life.left(at: start, connected: true)
        _ = life.graceExpired()
        let back = withoutNotes(life.returned(at: at(12 * 60), linkUp: true))
        #expect(back == [.resumeReconnect, .probe])
        #expect(banners(life.probeFinished(alive: true)) == ["Back after 12 min — connection held"])
    }

    @Test("An unanswered probe drops the link, then the reconnect is announced")
    func deadLinkReconnects() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        _ = life.left(at: start, connected: true)
        _ = life.graceExpired()
        _ = life.returned(at: at(2 * 3600), linkUp: true)

        let probe = life.probeFinished(alive: false)
        #expect(probe.contains(.dropLink(reason: "no answer after return")))
        #expect(banners(probe) == ["Back after 2 h — reconnecting…"])

        #expect(life.linkChanged(connected: false).isEmpty)
        #expect(banners(life.linkChanged(connected: true)) == ["Back after 2 h — reconnected"])
        #expect(life.linkChanged(connected: true).isEmpty)
    }

    @Test("A drop during grace notifies once, ends the grace, and reconnects on return")
    func dropWhileAway() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        _ = life.left(at: start, connected: true)

        #expect(withoutNotes(life.linkChanged(connected: false)) == [.endGrace, .notifyDisconnected])
        #expect(life.linkChanged(connected: false).isEmpty)
        #expect(life.graceExpired().isEmpty)

        let back = life.returned(at: at(300), linkUp: false)
        #expect(withoutNotes(back) == [
            .resumeReconnect, .banner("Disconnected while away — reconnecting…")
        ])
        #expect(banners(life.linkChanged(connected: true)) == ["Disconnected while away — reconnected"])
    }

    @Test("Coming back to a link already down reconnects without a probe")
    func returnToDownLink() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        _ = life.left(at: start, connected: true)
        _ = life.graceExpired()
        let back = withoutNotes(life.returned(at: at(90), linkUp: false))
        #expect(back == [.resumeReconnect, .banner("Back after 1 min — reconnecting…")])
    }

    @Test("Notification permission is asked once, on the first return from a connected session")
    func permissionAskedOnce() {
        var life = SessionLifecycle(askedNotificationPermission: false)
        _ = life.left(at: start, connected: true)
        #expect(life.returned(at: at(30), linkUp: true).contains(.requestNotificationPermission))
        _ = life.probeFinished(alive: true)
        _ = life.left(at: at(60), connected: true)
        #expect(!life.returned(at: at(90), linkUp: true).contains(.requestNotificationPermission))
    }

    @Test("Repeated or out-of-order inputs do nothing")
    func idempotent() {
        var life = SessionLifecycle(askedNotificationPermission: true)
        #expect(life.returned(at: start, linkUp: true).isEmpty)
        #expect(life.probeFinished(alive: false).isEmpty)
        #expect(life.graceExpired().isEmpty)
        _ = life.left(at: start, connected: true)
        #expect(life.left(at: at(1), connected: true).isEmpty)
    }

    @Test("Durations read naturally")
    func describe() {
        #expect(SessionLifecycle.describe(40) == "40 s")
        #expect(SessionLifecycle.describe(12 * 60 + 20) == "12 min")
        #expect(SessionLifecycle.describe(2 * 3600) == "2 h")
        #expect(SessionLifecycle.describe(2 * 3600 + 5 * 60) == "2 h 5 min")
    }
}
