import Foundation

/// Sound in the setup file (I9, D-149): the event-sound settings, the
/// player's own sound files, the notification rules, and which notifications
/// are on.
public extension SetupBundle {
    /// Which notifications are on. On the Mac these are app preferences; the
    /// setup carries them as a small file of their own, since the rest of the
    /// Mac's preferences don't travel.
    ///
    /// The Mac's "also while Proteles is in focus" stays behind: it's off by
    /// default there, and on iOS, where the connection ends soon after
    /// leaving the app, that would mean almost no notifications.
    struct NotificationSwitches: Codable, Equatable, Sendable {
        public var notificationsEnabled: Bool?
        public var notifyOnTells: Bool?
        public var notifyOnMention: Bool?

        public init(
            notificationsEnabled: Bool? = nil,
            notifyOnTells: Bool? = nil,
            notifyOnMention: Bool? = nil
        ) {
            self.notificationsEnabled = notificationsEnabled
            self.notifyOnTells = notifyOnTells
            self.notifyOnMention = notifyOnMention
        }

        /// From an installed setup, or nil if it carried none.
        public static func load(from home: URL) -> Self? {
            let url = home.appendingPathComponent(SetupBundle.notificationSwitchesPath)
            return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
        }
    }

    internal static let notificationSwitchesPath = "Settings/notification-switches.json"

    /// Whether the file at `path` is about sound. A setup without any (from a
    /// Mac app older than I9) leaves the device's own sound settings alone.
    internal static func isSound(_ path: String) -> Bool {
        path.hasPrefix("Sounds/") || path == "Settings/soundpack.json"
            || path == "Settings/notification-rules.json" || path == notificationSwitchesPath
    }

    /// Write the switches from the Mac's `Settings/preferences.json` into the
    /// setup being made. Returns whether there were any.
    internal static func writeNotificationSwitches(from home: URL, into content: URL) throws -> Bool {
        let preferences = home.appendingPathComponent("Settings/preferences.json")
        guard let data = try? Data(contentsOf: preferences),
              let switches = try? JSONDecoder().decode(NotificationSwitches.self, from: data),
              switches != NotificationSwitches()
        else { return false }
        let destination = content.appendingPathComponent(notificationSwitchesPath)
        try JSONEncoder().encode(switches).write(to: destination)
        return true
    }
}
