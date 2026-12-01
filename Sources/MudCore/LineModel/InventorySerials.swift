import Foundation

/// Pure logic for the **Inventory Serials** feature: group identical items
/// and render the grouped list with serial numbers + flag colours + counts.
/// Independent reimplementation of Fiendish's `aard_inventory_serials` (which
/// does the same via a MUSHclient miniwindow-free re-`Simulate`).
///
/// The rows come from the actionable-state model's carried items (S0b item 4,
/// #84), or for keyring and vault lists from ``ItemRow``, the model's own row
/// parser. Only id, flags, name and level matter for display.
public enum InventorySerials {
    /// Identical items grouped (same flags + name + level), with their serials.
    public struct Group: Equatable, Sendable {
        public let flags: String
        public let name: String
        public let level: Int
        public let ids: [String]

        public var count: Int {
            ids.count
        }
    }

    /// Item-flag → Aardwolf `@`-colour, mirroring the reference's `color_lookup`
    /// (blue aura, kept, magic, glowing, humming, invis, cursed, …). Unknown
    /// flags render in `@w`.
    private static let flagColour: [Character: String] = [
        "B": "@c", "R": "@R", "K": "@R", "M": "@B", "G": "@W", "H": "@C",
        "I": "@w", "C": "@D", "T": "@R", "E": "@G", "W": "@D"
    ]

    /// Group consecutive-or-not identical items (same flags+name+level),
    /// preserving first-seen order and collecting each group's serial ids.
    public static func group(_ items: [Item]) -> [Group] {
        var order: [String] = []
        var firstByKey: [String: Item] = [:] // first-seen item supplies flags/name/level
        var idsByKey: [String: [String]] = [:]
        for item in items {
            let key = "\(item.flags)\u{1}\(item.name)\u{1}\(item.level)"
            if firstByKey[key] == nil {
                firstByKey[key] = item
                order.append(key)
            }
            idsByKey[key, default: []].append(String(item.objectID))
        }
        return order.compactMap { key in
            guard let first = firstByKey[key] else { return nil }
            return Group(flags: first.flags, name: first.name, level: first.level, ids: idsByKey[key] ?? [])
        }
    }

    /// Render one group to an Aardwolf `@`-coded line, matching the reference's
    /// layout: a `(N)` count when >1, the flag tokens, the name, the serial(s)
    /// (or `many` when >3), and the level. `serialsColour` colours the brackets
    /// + name suffix (default `@w`).
    public static func renderGroup(_ group: Group, serialsColour: String = "@w") -> String {
        let count = group.count > 1 ? "@W(\(pad2(group.count))) @w" : "     "
        let flagTokens = group.flags.map { char in
            "\(flagColour[char] ?? "@w")(\(char))@w"
        }.joined()
        let serials = group.ids.count < 4 ? group.ids.joined(separator: ",") : "many"
        return "\(count)\(flagTokens) \(group.name)\(serialsColour)  [\(serials)]  @W(@G\(group.level)@W)@w"
    }

    /// Render a list of items (group → lines).
    public static func render(items: [Item], serialsColour: String = "@w") -> [String] {
        group(items).map { renderGroup($0, serialsColour: serialsColour) }
    }

    /// Render a captured block's lines (parse → group → lines); lines that
    /// aren't rows are dropped.
    public static func render(rows: [String], serialsColour: String = "@w") -> [String] {
        render(items: rows.compactMap { ItemRow.parse($0) }, serialsColour: serialsColour)
    }

    private static func pad2(_ value: Int) -> String {
        value < 10 ? " \(value)" : "\(value)"
    }
}
