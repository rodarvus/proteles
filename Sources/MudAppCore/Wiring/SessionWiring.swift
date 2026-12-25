import MudCore
import MudUI
import SwiftUI

/// The session wiring a window's root view runs (moved out of the macOS
/// `ContentView` in I0b, D-131): it drains the session's streams into
/// ``SessionLiveState`` and its services, and pushes the session preferences
/// into the session whenever they change.
///
/// These stay SwiftUI `.task`s on the root view, as they were, so they start
/// when it appears and are cancelled when it goes away, exactly as before.
/// The `@AppStorage` keys and defaults are unchanged. The platform hooks:
/// `onGMCPState` sees each GMCP snapshot after the shared model has it (macOS
/// feeds the updater's mid-combat guard), and `onCharacter` receives the
/// character key on each connect (macOS points the Levels panel at it).
public struct SessionWiring: ViewModifier {
    let app: AppSession
    let live: SessionLiveState
    let onGMCPState: @MainActor (GMCPState) -> Void
    let onCharacter: @MainActor (String) -> Void

    @AppStorage("omitBlankLines") private var omitBlankLines = false
    @AppStorage("scriptErrorsInOutput") private var scriptErrorsInOutput = true
    /// Hide leftover Aardwolf tag lines ({rname}/{coords}/…) from output.
    @AppStorage("gagTagLines") private var gagTagLines = false
    /// Rich Exits: clickable exit hyperlinks in the main output.
    @AppStorage("richExits") private var richExits = false
    /// Connection preferences.
    @AppStorage("autoReconnect") private var autoReconnect = true
    @AppStorage("autoRecordSessions") private var autoRecordSessions = true
    @AppStorage("keepAlive") private var keepAlive = true
    /// User session logging; takes effect on the next connect.
    @AppStorage("sessionLogging") private var sessionLogging = false
    @AppStorage("sessionLogFormat") private var sessionLogFormat = "text"
    /// Notifications.
    @AppStorage("notificationsEnabled") private var notificationsEnabled = false
    @AppStorage("notifyOnTells") private var notifyOnTells = true
    @AppStorage("notifyOnMention") private var notifyOnMention = true
    @AppStorage(NotificationRulesStorage.key) private var notificationRulesData = Data()
    /// Deliver notifications even while Proteles is frontmost (opt-out of
    /// suppress-when-focused).
    @AppStorage("notifyWhenFocused") private var notifyWhenFocused = false

    private var session: SessionController {
        app.session
    }

    public func body(content: Content) -> some View {
        content
            .task {
                for await networkState in session.connectionStates {
                    live.noteConnection(networkState, app: app, onCharacter: onCharacter)
                }
            }
            // Keep the resume breadcrumb fresh through a long session (#42).
            .task { await live.refreshResumeTokenLoop(app) }
            .task {
                for await snapshot in await session.gmcpState.subscribe() {
                    PerformanceProbe.shared.measure(
                        "ui.gmcp-model.apply",
                        events: 1,
                        thresholdMS: 50
                    ) {
                        live.gmcp.state = snapshot
                    }
                    onGMCPState(snapshot)
                }
            }
            // The game's echo state, for the command field's masked entry (I4).
            .task {
                for await echoOff in session.echoStates {
                    live.serverEchoing = echoOff
                }
            }
            // The question waiting at login, shown under the output (#126).
            .task {
                for await question in session.loginQuestions.updates {
                    live.loginQuestion = question
                }
            }
            // Feed recent output lines to the Tab-completion word source.
            .task {
                for await line in await session.scrollbackStore.subscribe() {
                    live.recentLines.append(line.text)
                }
            }
            .modifier(preferencePushes)
            .task {
                // A banner's sound is a cue (S1 step 5): the same player as the soundpack.
                await live.notifications.consume(from: session) { live.cuePlayer.play($0) }
            }
            .task {
                // Render soundpack/plugin cues (#10) — AVAudioPlayer one-shots.
                live.cuePlayer.onNote = { note in Task { await session.recordNote(note) } }
                for await cue in session.soundCues {
                    live.cuePlayer.play(cue)
                }
            }
            .task {
                // Speak TTS requests (#9) — app voice or VoiceOver routing.
                for await request in session.speechRequests {
                    live.speech.handle(request)
                }
            }
            .task {
                // Apply script/plugin button-bar changes (#15 v3) to the live bar.
                for await command in session.buttonCommands {
                    await app.scripts.applyButtonCommand(command)
                }
            }
            // One-time per-character feed-setup offer (#87).
            .feedSetupPrompt(session: session)
    }

    /// Each session preference, pushed on appear and whenever it changes.
    private var preferencePushes: PreferencePushes {
        PreferencePushes(
            session: session,
            notifications: live.notifications,
            values: .init(
                scriptErrorsInOutput: scriptErrorsInOutput,
                omitBlankLines: omitBlankLines,
                gagTagLines: gagTagLines,
                richExits: richExits,
                autoReconnect: autoReconnect,
                autoRecordSessions: autoRecordSessions,
                keepAlive: keepAlive,
                sessionLogging: sessionLogging,
                sessionLogFormat: sessionLogFormat,
                notificationsEnabled: notificationsEnabled,
                notifyOnTells: notifyOnTells,
                notifyOnMention: notifyOnMention,
                notificationRulesData: notificationRulesData,
                notifyWhenFocused: notifyWhenFocused
            )
        )
    }
}

public extension View {
    /// Run the session wiring for `app` on this view (see ``SessionWiring``).
    func sessionWiring(
        _ app: AppSession,
        live: SessionLiveState,
        onGMCPState: @escaping @MainActor (GMCPState) -> Void = { _ in },
        onCharacter: @escaping @MainActor (String) -> Void = { _ in }
    ) -> some View {
        modifier(SessionWiring(
            app: app,
            live: live,
            onGMCPState: onGMCPState,
            onCharacter: onCharacter
        ))
    }
}
