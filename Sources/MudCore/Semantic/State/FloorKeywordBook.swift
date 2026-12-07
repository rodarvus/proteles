import Foundation

/// The keyword a floor item resolves to, and where it came from (S0b item 7,
/// #84; `docs/plans/S0B_ITEM7_PROPOSAL.md` §3.4). Resolution, first hit
/// wins:
///
/// 1. the **player's name** for the item — Proteles-owned
///    (``FloorKeywordOverrideStore``), what a lens's custom field writes;
/// 2. **`corpse`**, for a corpse;
/// 3. the **first candidate** (``FloorKeyword/candidates(_:)``).
///
/// Mirrors ``MobKeywordBook``. Saved names are keyed `area → lowercased
/// description`: the same description can be a different item elsewhere.
/// An item a player dropped keeps its description wherever it lies, so its
/// saved name stays in the area it was saved in.
public struct FloorKeywordBook: Sendable, Equatable {
    /// Where a resolved keyword came from, so a surface can show a guess
    /// differently from one the player set.
    public enum Source: String, Sendable, Codable {
        case player, corpse, guess
    }

    public struct Resolved: Sendable, Equatable {
        public let keyword: String
        public let source: Source
    }

    /// `area → lowercased description → keyword`, set by the player.
    public private(set) var overrides: [String: [String: String]]

    public init(overrides: [String: [String: String]] = [:]) {
        self.overrides = overrides.mapValues { descriptions in
            Dictionary(descriptions.map { ($0.key.lowercased(), $0.value) }) { first, _ in first }
        }
    }

    /// The keyword for `item` in `area`, and its source; `nil` when the
    /// player hasn't named it and nothing in it could be a keyword.
    public func resolve(_ item: FloorItem, area: String?) -> Resolved? {
        if let area, let keyword = overrides[area]?[item.description.lowercased()] {
            return Resolved(keyword: keyword, source: .player)
        }
        if item.isCorpse { return Resolved(keyword: "corpse", source: .corpse) }
        return item.candidates.first.map { Resolved(keyword: $0, source: .guess) }
    }

    /// Set the player's keyword for the item described as `description` in
    /// `area`; `nil` or blank clears it. Returns whether anything changed.
    @discardableResult
    public mutating func setOverride(_ keyword: String?, for description: String, area: String) -> Bool {
        let key = description.lowercased()
        let value = keyword?.trimmingCharacters(in: .whitespaces)
        let new = (value?.isEmpty ?? true) ? nil : value
        guard overrides[area]?[key] != new else { return false }
        overrides[area, default: [:]][key] = new
        if overrides[area]?.isEmpty == true { overrides[area] = nil }
        return true
    }
}
