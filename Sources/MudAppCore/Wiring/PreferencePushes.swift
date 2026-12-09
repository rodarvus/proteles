import Foundation
import MudCore
import SwiftUI

/// Pushes each session preference into the session on appear and whenever it
/// changes — one `.task(id:)` per preference, as the macOS `ContentView` ran
/// them before I0b. Split from ``SessionWiring`` for the body-length budget;
/// ``SessionWiring`` owns the `@AppStorage` values and passes them in.
struct PreferencePushes: ViewModifier {
    struct Values {
        var scriptErrorsInOutput: Bool
        var omitBlankLines: Bool
        var gagTagLines: Bool
        var richExits: Bool
        var autoReconnect: Bool
        var autoRecordSessions: Bool
        var keepAlive: Bool
        var sessionLogging: Bool
        var sessionLogFormat: String
        var notificationsEnabled: Bool
        var notifyOnTells: Bool
        var notifyOnMention: Bool
        var notificationRulesData: Data
        var notifyWhenFocused: Bool
    }

    let session: SessionController
    let notifications: NotificationController
    let values: Values

    func body(content: Content) -> some View {
        content
            .task(id: values.scriptErrorsInOutput) {
                await session.setScriptErrorsInOutput(values.scriptErrorsInOutput)
            }
            .task(id: values.omitBlankLines) {
                await session.setOmitBlankLines(values.omitBlankLines)
            }
            .task(id: values.gagTagLines) {
                await session.setGagTagLines(values.gagTagLines)
            }
            .task(id: values.richExits) {
                await session.setRichExitsEnabled(values.richExits)
            }
            .task(id: values.autoReconnect) {
                await session.setReconnectEnabled(values.autoReconnect)
            }
            .task(id: values.autoRecordSessions) {
                await session.setAutoRecord(values.autoRecordSessions)
            }
            .task(id: values.keepAlive) {
                await session.setKeepAliveEnabled(values.keepAlive)
            }
            .task(id: values.sessionLogging) {
                await session.setLoggingEnabled(values.sessionLogging)
            }
            .task(id: values.sessionLogFormat) {
                await session.setLogFormat(values.sessionLogFormat == "html" ? .html : .text)
            }
            .task(id: values.notificationsEnabled) {
                await session.setNotificationsEnabled(values.notificationsEnabled)
                if values.notificationsEnabled { notifications.requestAuthorizationIfNeeded() }
            }
            .task(id: notificationRulesID) {
                await session.setNotificationRules(
                    tells: values.notifyOnTells,
                    mention: values.notifyOnMention
                )
                await session.setCustomNotificationRules(.decoded(from: values.notificationRulesData))
            }
            .task(id: values.notifyWhenFocused) {
                notifications.notifyWhenFocused = values.notifyWhenFocused
            }
    }

    /// Re-run the rules push when any of its three inputs changes (the same
    /// identity the macOS `ContentView` used).
    private var notificationRulesID: String {
        "\(values.notifyOnTells)|\(values.notifyOnMention)|\(values.notificationRulesData.hashValue)"
    }
}
