import Foundation
import MudCore

/// `[NotificationRule]` ↔ JSON `Data` for `@AppStorage`-backed persistence, so
/// the Preferences window and the main window observe the same global set via
/// UserDefaults (consistent with the phase-1 notification prefs).
public extension [NotificationRule] {
    var encoded: Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func decoded(from data: Data) -> [NotificationRule] {
        (try? JSONDecoder().decode([NotificationRule].self, from: data)) ?? []
    }
}

/// The UserDefaults key the rule editor + the session-push task share.
public enum NotificationRulesStorage {
    public static let key = "notificationRulesData"
}
