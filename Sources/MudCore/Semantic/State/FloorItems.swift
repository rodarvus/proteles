import Foundation

/// What lies on the floor of the room (S0b item 7, #84;
/// `docs/plans/S0B_ITEM7_PROPOSAL.md`), from `{roomobjs}`: one line per
/// item, as its **long (room) description** — never its short name or
/// objectid, which the feed doesn't carry.
///
/// So an item has no known keyword. It gets **candidates** instead
/// (``FloorKeyword/candidates(_:)``), ordered best first, and the keyword it
/// resolves to through ``FloorKeywordBook``: the player's saved name, then
/// `corpse` for a corpse, then the first candidate. Acting on it — trying the
/// first candidate, offering the rest, saving a custom name — is a lens's
/// job, not the model's.
public struct FloorItems: Sendable, Equatable {
    /// The items in the order the game listed them; empty when the floor is.
    public internal(set) var items: [FloorItem]
    /// When this list arrived (it's replaced, never edited, by the next).
    public internal(set) var since: Date
    /// The room `room.info` last named when the list arrived.
    public let room: Int?
    /// Its zone, which keys the player's saved names.
    public let area: String?
    /// The block's lines as sent: an identical block (the heartbeat's) is
    /// recognised by these alone, before any parsing.
    let lines: [String]

    init(lines: [String], room: Int?, area: String?, since: Date, book: FloorKeywordBook) {
        self.lines = lines
        self.room = room
        self.area = area
        self.since = since
        items = lines.compactMap(FloorItem.parse)
        resolve(with: book)
    }

    /// Resolve every item's keyword through `book`, then mark the ambiguous
    /// ones. Returns whether anything changed.
    @discardableResult
    mutating func resolve(with book: FloorKeywordBook) -> Bool {
        let before = items
        for index in items.indices {
            items[index].keyword = book.resolve(items[index], area: area)
        }
        for index in items.indices {
            items[index].isAmbiguous = items[index].keyword
                .map { isShared($0.keyword, except: index) } ?? false
        }
        return items != before
    }

    /// Whether another line could answer to `keyword`: one of its
    /// candidates, or its own keyword, starts with it (the game matches a
    /// typed word as a prefix of a keyword).
    private func isShared(_ keyword: String, except index: Int) -> Bool {
        items.indices.contains { other in
            guard other != index else { return false }
            let item = items[other]
            return item.candidates.contains { $0.hasPrefix(keyword) }
                || item.keyword.map { $0.keyword.hasPrefix(keyword) } == true
        }
    }
}

/// One line of `{roomobjs}`.
public struct FloorItem: Sendable, Equatable {
    /// How many identical items the line stands for: `( 2)` in front, else 1.
    public let count: Int
    /// The flag letters in front (`(M)(G)`), in order.
    public let flags: [Item.Flag]
    /// The long description, after the count and flags. Name qualities such
    /// as `(Polished)` stay: they're part of the item's name.
    public let description: String
    /// `The [adjective] corpse of … .`: an NPC's or a player's corpse,
    /// whose keyword is always `corpse`.
    public let isCorpse: Bool
    /// Words the keyword might be, best first; `["corpse"]` for a corpse.
    public let candidates: [String]
    /// The keyword the book resolves this item to, with its source; `nil`
    /// when nothing in the description could be a keyword.
    public internal(set) var keyword: FloorKeywordBook.Resolved?
    /// Whether ``keyword`` could also match another line on the floor, so
    /// acting on it might take the wrong item. Only as far as the other
    /// lines' candidates show: their real keywords are unknown.
    public internal(set) var isAmbiguous = false

    public init(count: Int, flags: [Item.Flag], description: String) {
        self.count = count
        self.flags = flags
        self.description = description
        isCorpse = FloorKeyword.isCorpse(description)
        candidates = isCorpse ? ["corpse"] : FloorKeyword.candidates(description)
    }

    /// Parse one `{roomobjs}` line: leading spaces, an optional count
    /// `( 2)`, then single-letter flag groups `(M)(G)`, each optionally
    /// followed by a space. The first group that isn't a flag ends the run.
    /// `nil` for a line with nothing left.
    static func parse(_ line: String) -> FloorItem? {
        var rest = Substring(line).drop { $0 == " " }
        var count = 1
        if rest.first == "(", let close = rest.firstIndex(of: ")") {
            let inside = rest[rest.index(after: rest.startIndex)..<close].trimmingCharacters(in: .whitespaces)
            if let number = Int(inside), number > 0 {
                count = number
                rest = rest[rest.index(after: close)...].drop { $0 == " " }
            }
        }
        var flags: [Item.Flag] = []
        while let flag = leadingFlag(rest) {
            flags.append(flag)
            rest = rest.dropFirst(3)
            if rest.first == " " { rest = rest.dropFirst() }
        }
        let description = rest.trimmingCharacters(in: .whitespaces)
        guard !description.isEmpty else { return nil }
        return FloorItem(count: count, flags: flags, description: description)
    }

    /// The flag in a leading `(X)` group, when `X` is one of ``Item/Flag``.
    private static func leadingFlag(_ text: Substring) -> Item.Flag? {
        let group = text.prefix(3)
        guard group.count == 3, group.first == "(", group.last == ")" else { return nil }
        return Item.Flag(rawValue: group[group.index(after: group.startIndex)])
    }
}
