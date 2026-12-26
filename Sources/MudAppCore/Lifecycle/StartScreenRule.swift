import Foundation
import MudCore

/// When the app opens on the start screen instead of the worlds (#127,
/// D-153): only on an untouched install, until a character has been in the
/// game.
public enum StartScreenRule {
    /// Set once a character has been in the game on this device.
    public static let hasPlayedKey = "hasPlayed"

    /// `worlds` is what's saved: a fresh install has the one Aardwolf world
    /// it was seeded with, unedited.
    public static func isDue(worlds: [WorldProfile], hasPlayed: Bool) -> Bool {
        guard !hasPlayed, worlds.count == 1, let only = worlds.first else { return false }
        let seed = WorldProfile.aardwolfDefault
        return only == WorldProfile(
            id: only.id,
            name: seed.name,
            host: seed.host,
            port: seed.port,
            encoding: seed.encoding,
            autoconnect: seed.autoconnect,
            transport: seed.transport
        )
    }

    /// An app updated from before the start screen existed has played if it
    /// ever connected, which left a `starterButtonsSeeded.…` mark.
    public static func adoptEarlierPlay(_ defaults: UserDefaults) {
        guard defaults.object(forKey: hasPlayedKey) == nil else { return }
        let connected = defaults.dictionaryRepresentation().keys
            .contains { $0.hasPrefix("starterButtonsSeeded.") }
        defaults.set(connected, forKey: hasPlayedKey)
    }
}
