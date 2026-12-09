import Foundation

/// What Proteles remembers about one character's feed setup (#87). Aardwolf
/// keeps tag families and `invmon` per character, server-side, so this is
/// keyed on the character's name from GMCP `char.base`, not on the world
/// profile.
public struct CharacterFeedSetupRecord: Codable, Sendable, Equatable {
    /// The one-time offer has been made for this character.
    public var offered = false
    /// The player said yes: from now on the baselines (`eqdata`, `slist`)
    /// are asked for, hidden, at each login (D-133).
    public var accepted = false
    /// The player turned the login checks off (`feeds off`, or "Don't check
    /// this character again").
    public var checksOff = false

    public init(offered: Bool = false, accepted: Bool = false, checksOff: Bool = false) {
        self.offered = offered
        self.accepted = accepted
        self.checksOff = checksOff
    }
}

/// One small JSON file per character under `State/characters/`.
public struct CharacterFeedSetupStore: Sendable {
    let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The store at `~/Documents/Proteles/State/characters/`, or nil if it
    /// can't be created.
    public static func standard() -> CharacterFeedSetupStore? {
        guard let dir = try? ProtelesPaths.characterStateDirectory() else { return nil }
        return CharacterFeedSetupStore(directory: dir)
    }

    public func load(character: String) -> CharacterFeedSetupRecord {
        guard let data = try? Data(contentsOf: fileURL(for: character)),
              let record = try? JSONDecoder().decode(CharacterFeedSetupRecord.self, from: data)
        else { return CharacterFeedSetupRecord() }
        return record
    }

    public func save(_ record: CharacterFeedSetupRecord, character: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(record) else { return }
        try? data.write(to: fileURL(for: character), options: .atomic)
    }

    func fileURL(for character: String) -> URL {
        directory.appendingPathComponent("\(Self.key(for: character)).json")
    }

    /// Lowercased, path-safe: Aardwolf names are letters only, but the key
    /// must never escape the directory whatever arrives.
    static func key(for character: String) -> String {
        let kept = character.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        let key = String(String.UnicodeScalarView(kept))
        return key.isEmpty ? "unknown" : key
    }
}
