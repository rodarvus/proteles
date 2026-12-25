import Foundation
import MudCore
import MudUI
import Observation

/// The per-window state the session wiring keeps: what the connection is doing,
/// the resume banner, the live GMCP snapshot, the completion sources, and the
/// notification/cue/speech services that render the session's streams.
///
/// Moved out of the macOS `ContentView` in I0b (D-131). The window's root view
/// owns one as `@State`, exactly as it owned these pieces before, and hands it
/// to ``SessionWiring``, which runs the tasks that keep it current. The root
/// view reads ``connectionState`` and ``resumeBanner``; everything else is held
/// by reference so per-event writes don't re-render it (the #61/#64 lesson).
@MainActor
@Observable
public final class SessionLiveState {
    /// The connection as the status bar shows it.
    public var connectionState: StatusBarView.ConnectionState = .disconnected
    /// Non-nil while a post-restart reconnect is in flight (#42): the banner text
    /// ("Updated to vX — reconnecting…" / "Reconnecting…"), cleared on connect.
    public var resumeBanner: String?
    /// A resume note set at launch and flushed to the transcript on the first
    /// `.connected` (when the recorder is open), so resume is auditable (#42).
    @ObservationIgnored var pendingResumeNote: String?
    /// True while the game has echo off (a password prompt). The iOS command
    /// field masks what's typed and keeps it out of history (I4, #98).
    public var serverEchoing = false
    /// The question the game is waiting on at login (#126), shown under the
    /// output by ``LoginQuestionView``.
    public var loginQuestion: Line?

    /// Live GMCP snapshot, as an `@Observable` *reference* (#61): the wiring
    /// writes `gmcp.state` per update, but the root view never reads it — only
    /// the leaf views (gauge bar, Character/Group panels) do, so a
    /// `char.vitals` per swing or `room.info` per room re-renders those leaves
    /// instead of diffing the whole window (the measured cause of the
    /// multi-second main-thread stalls during campaign play).
    @ObservationIgnored public let gmcp = GMCPStateModel()
    /// Recent output lines (plain text), the word source for Tab completion.
    @ObservationIgnored public let recentLines = RecentLineBuffer()
    /// dinv item-keyword cache for `wear`/`wield`/… completion (#32 B).
    @ObservationIgnored public let itemCompletions = ItemCompletionCache()
    /// Installed plugins' verb + subcommand grammar for completion (#31).
    @ObservationIgnored public let pluginCommands = PluginCommandCache()
    /// Posts session notifications (tells/mentions) as user notifications.
    @ObservationIgnored public let notifications = NotificationController()
    /// Plays soundpack/plugin cues (#10) from the session's sound stream.
    @ObservationIgnored public let cuePlayer = CuePlayerController()
    /// Speaks TTS requests (#9) — the app voice or VoiceOver routing.
    @ObservationIgnored public let speech = SpeechController()

    public init() {}

    /// The status-bar form of a network state.
    public static func map(
        _ state: NetworkConnection.State
    ) -> StatusBarView.ConnectionState {
        switch state {
        case .disconnected: .disconnected
        case .connecting: .connecting
        case .connected: .connected
        case .closing: .reconnecting
        }
    }

    /// Connect at launch when resuming after a restart (#42) — even if
    /// autoconnect is off, since we were connected when the process restarted —
    /// or when the active world autoconnects. The caller has already loaded
    /// the worlds and handled first-run.
    public func resumeOrAutoconnect(_ app: AppSession) async {
        if let resumeToken = app.resumeToken {
            let updated = resumeToken.wasUpdated(runningVersion: MudCore.version)
            resumeBanner = updated
                ? "Updated to \(MudCore.version) — reconnecting…"
                : "Reconnecting…"
            // Defer the transcript note until the connection (and its recorder)
            // is up — emitting it here, pre-connect, is lost. noteConnection
            // flushes it on the first .connected, making resume auditable (#42).
            pendingResumeNote = "session resumed (was v\(resumeToken.appVersion), "
                + "now v\(MudCore.version), \(updated ? "post-update" : "restart"))"
        }
        if let active = app.worlds.activeProfile, active.autoconnect || app.resumeToken != nil {
            SessionLogFiles.context.worldName = active.name
            await app.scripts.load(forProfile: active.id)
            try? await app.session.connect(
                to: active.endpoint,
                autologin: app.worlds.autologinPlan(for: active)
            )
        }
    }

    /// Track a connection-state change. On `.connected`: reset the performance
    /// probe, clear the resume banner, refresh the resume breadcrumb, refresh
    /// the per-character completion caches (and tell the app the character key
    /// via `onCharacter`), and flush the deferred resume note.
    public func noteConnection(
        _ networkState: NetworkConnection.State,
        app: AppSession,
        onCharacter: @escaping @MainActor (String) -> Void
    ) {
        connectionState = Self.map(networkState)
        guard case .connected = networkState else { return }
        PerformanceProbe.shared.reset()
        resumeBanner = nil
        writeResumeToken(app)
        // Point the per-character consumers (the app's, then the dinv
        // item-keyword completion cache, #32 B) at this character.
        if let id = app.worlds.activeProfile?.id {
            Task {
                let character = await ScriptsModel.characterKey(forProfile: id)
                onCharacter(character)
                itemCompletions.refresh(character: character)
            }
            pluginCommands.refresh(forProfile: id) // plugin verbs + subcommands (#31)
        }
        // Flush the deferred resume note now the recorder is up.
        if let note = pendingResumeNote {
            pendingResumeNote = nil
            Task { await app.session.recordNote(note) }
        }
    }

    /// Refresh the resume breadcrumb while connected.
    public func writeResumeToken(_ app: AppSession) {
        guard connectionState == .connected, let id = app.worlds.activeProfile?.id else { return }
        try? app.resumeStore?.write(
            ResumeToken(worldID: id, appVersion: MudCore.version, stamp: Date())
        )
    }

    /// Keep the resume breadcrumb fresh through a long session (#42).
    public func refreshResumeTokenLoop(_ app: AppSession) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            writeResumeToken(app)
        }
    }
}
