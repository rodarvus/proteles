import MudAppCore
import MudCore
import MudUI
import SwiftUI
import UIKit
import UserNotifications

/// Applies ``SessionLifecycle``'s decisions on iOS (I2, #96): the background
/// grace, pausing and resuming reconnect, the probe on return, the "you were
/// away" banner and the disconnect notification. The decisions themselves
/// are made, and tested, in MudAppCore.
@MainActor
@Observable
final class LifecycleDriver {
    /// The "you were away" banner, while it shows.
    private(set) var banner: String?

    /// Go back to the world list.
    @ObservationIgnored var onShowWorlds: () -> Void = {}

    @ObservationIgnored private var machine: SessionLifecycle
    @ObservationIgnored private let model: ClientModel
    @ObservationIgnored private let live: SessionLiveState
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    /// Session calls run one after another, in the order decided.
    @ObservationIgnored private var sessionCalls: Task<Void, Never>?

    private static let askedPermissionKey = "lifecycle.askedNotificationPermission"
    /// How long the game has to answer the probe on return.
    static let probeTimeout: Duration = .seconds(15)

    init(model: ClientModel, live: SessionLiveState) {
        self.model = model
        self.live = live
        machine = SessionLifecycle(
            askedNotificationPermission: UserDefaults.standard.bool(forKey: Self.askedPermissionKey)
        )
    }

    // MARK: - Inputs

    func scenePhaseChanged(to phase: ScenePhase) {
        let connected = live.connectionState == .connected
        switch phase {
        case .background:
            apply(machine.left(
                at: Date(),
                connected: connected,
                endedByPlayer: model.session.endedByPlayer
            ))
        case .active:
            apply(machine.returned(at: Date(), linkUp: connected))
        default:
            break // inactive: Control Center, the app switcher. Not leaving.
        }
    }

    func connectionChanged(to state: StatusBarView.ConnectionState) {
        switch state {
        case .connected: apply(machine.linkChanged(connected: true))
        case .disconnected:
            let ended = model.session.endedByPlayer
            apply(machine.linkChanged(connected: false, endedByPlayer: ended))
        case .connecting, .reconnecting: break
        }
    }

    /// The user acted: the banner has done its job.
    func dismissBanner() {
        bannerTask?.cancel()
        banner = nil
    }

    // MARK: - Actions

    private func apply(_ actions: [SessionLifecycle.Action]) {
        for action in actions {
            if let call = Self.sessionCall(for: action) {
                callSession(call)
                continue
            }
            if applyToScreen(action) { continue }
            switch action {
            case .beginGrace: beginGrace()
            case .endGrace: endGrace()
            case .writeResumeToken: live.writeResumeToken(model.appSession)
            case .notifyDisconnected: notifyDisconnected()
            case .requestNotificationPermission: requestNotificationPermission()
            case .probe: probe()
            case .pauseReconnect, .resumeReconnect, .dropLink, .note, .showWorlds, .banner: break
            }
        }
    }

    /// The actions the player sees in the app itself. False for the others.
    private func applyToScreen(_ action: SessionLifecycle.Action) -> Bool {
        switch action {
        case .showWorlds: onShowWorlds()
        case .banner(let text): show(text)
        default: return false
        }
        return true
    }

    /// The actions that are a call into the session, as that call.
    private static func sessionCall(
        for action: SessionLifecycle.Action
    ) -> (@Sendable (SessionController) async -> Void)? {
        switch action {
        case .pauseReconnect: { await $0.setReconnectPaused(true) }
        case .resumeReconnect: { await $0.setReconnectPaused(false) }
        case .dropLink(let reason): { await $0.dropLink(reason: reason) }
        case .note(let text): { await $0.recordNote(text) }
        default: nil
        }
    }

    private func callSession(_ call: @escaping @Sendable (SessionController) async -> Void) {
        let session = model.session
        let previous = sessionCalls
        sessionCalls = Task {
            await previous?.value
            await call(session)
        }
    }

    private func beginGrace() {
        guard backgroundTask == .invalid else { return }
        let name = "Proteles session"
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // Runs on the main thread just before iOS ends the time; the task
            // must be ended before this returns.
            MainActor.assumeIsolated { self?.graceExpired() }
        }
    }

    private func graceExpired() {
        apply(machine.graceExpired())
        endGrace()
    }

    private func endGrace() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func probe() {
        let session = model.session
        Task {
            let alive = await session.probeLink(timeout: Self.probeTimeout)
            apply(machine.probeFinished(alive: alive))
        }
    }

    private func show(_ text: String) {
        bannerTask?.cancel()
        banner = text
        // "…reconnecting…" waits for its outcome, which replaces it.
        let shown: Duration = text.hasSuffix("…") ? .seconds(60) : .seconds(6)
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: shown)
            guard !Task.isCancelled, self?.banner == text else { return }
            self?.banner = nil
        }
    }

    private func notifyDisconnected() {
        let world = model.worlds.activeProfile?.name ?? ""
        let content = UNMutableNotificationContent()
        content.title = world.isEmpty ? "Disconnected" : "Disconnected from \(world)"
        content.body = "Proteles will reconnect when you come back."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "proteles.lifecycle.disconnected", content: content, trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    private func requestNotificationPermission() {
        UserDefaults.standard.set(true, forKey: Self.askedPermissionKey)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}
