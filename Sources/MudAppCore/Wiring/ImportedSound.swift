import Foundation
import MudCore

/// Takes up the sound half of an imported setup (I9, D-149). The files
/// themselves (`soundpack.json`, `Sounds/`) work where they land; the
/// notification rules and switches live in the app's preferences.
public enum ImportedSound {
    /// Read the rules and switches under `home` into `defaults`. What the
    /// setup doesn't say keeps its value.
    public static func adopt(from home: URL, into defaults: UserDefaults) {
        let rulesFile = home.appendingPathComponent("Settings/notification-rules.json")
        let data = (try? Data(contentsOf: rulesFile)) ?? Data()
        if let rules = try? JSONDecoder().decode([NotificationRule].self, from: data) {
            defaults.set(rules.encoded, forKey: NotificationRulesStorage.key)
        }
        guard let switches = SetupBundle.NotificationSwitches.load(from: home) else { return }
        for (key, value) in [
            ("notificationsEnabled", switches.notificationsEnabled),
            ("notifyOnTells", switches.notifyOnTells),
            ("notifyOnMention", switches.notifyOnMention)
        ] {
            if let value { defaults.set(value, forKey: key) }
        }
    }
}
