import Foundation

/// A global quest the game has told you that you can join, and that you
/// haven't joined yet (D-144). The iOS Search-and-Destroy card offers it as
/// its first line, `gq join <number>`.
public struct JoinableGlobalQuest: Sendable, Equatable, Hashable {
    /// Before the start (`Preparing` in `gq list`) or after it (`Active`).
    public enum Phase: Sendable, Equatable, Hashable {
        case preparing, running
    }

    public let number: Int
    public let minLevel: Int
    public let maxLevel: Int
    public var phase: Phase

    public init(number: Int, minLevel: Int, maxLevel: Int, phase: Phase) {
        self.number = number
        self.minLevel = minLevel
        self.maxLevel = maxLevel
        self.phase = phase
    }

    /// The command that joins it.
    public var joinCommand: String {
        "gq join \(number)"
    }

    func admits(level: Int?) -> Bool {
        guard let level else { return true }
        return (minLevel...maxLevel).contains(level)
    }
}

/// Which global quests you can join, read from what the game says.
///
/// Aardwolf announces a global quest only to the players who can join it
/// (your recordings: 310 announcements among ~5,600 global quests, the rest
/// seen only by their "won by" line), so the three-line declaration is the
/// "you can join" signal. `gq list` marks the same with `***`, which covers
/// a quest announced before you connected. A quest stops being joinable when
/// you join it (or leave it), when it is cancelled, won or over, when the
/// game refuses your join, or when your level leaves its range. After the first win it is not
/// offered: no recording shows a join then.
///
/// Every shape here comes from the recordings; the tests replay real lines.
public struct GlobalQuestTracker: Sendable, Equatable {
    /// What a line meant to the tracker.
    public enum Disposition: Sendable, Equatable {
        /// Not about global quests.
        case ignored
        /// A global quest line; the caller shows it as usual.
        case observed
        /// Part of a `gq list` table: the caller may hide it when the list
        /// was asked for quietly.
        case listing
    }

    /// Joinable quests, oldest first.
    public private(set) var joinable: [JoinableGlobalQuest] = []
    /// The character's level, from `char.status`; nil until one arrives.
    public private(set) var level: Int?
    /// Rows read so far while inside a `gq list` table; nil outside one.
    private var listing: [JoinableGlobalQuest]?
    /// Quests never to offer again this connection: joined, left, ended,
    /// refused, or listed without `***`. A start line for one (it goes to
    /// participants too) must not bring it back.
    private var settled: Set<Int> = []

    public init() {}

    /// The quest the card offers.
    public var first: JoinableGlobalQuest? {
        joinable.first
    }

    /// Whether a `gq list` table is being read.
    public var isReadingListing: Bool {
        listing != nil
    }

    // MARK: - Lines

    /// Read one line of game output (plain text, no colour).
    public mutating func observe(_ text: String) -> Disposition {
        if listing != nil { return observeListing(text) }
        if text.hasPrefix("Global Quest") { return observeAnnouncement(text) }
        if Self.participantPrefixes.contains(where: text.hasPrefix) {
            if let number = Self.number(in: text) { remove(number) }
            return .observed
        }
        if text.hasPrefix("Num "), text.contains(" Status "), text.contains(" Players") {
            listing = []
            return .listing
        }
        return .ignored
    }

    /// Joining a quest, and leaving it.
    private static let participantPrefixes = [
        "You have now joined Global Quest # ", "You are no longer part of Global Quest # "
    ]

    /// The character's level changed (or was reported again).
    public mutating func observe(level: Int) {
        self.level = level
        joinable.removeAll { !$0.admits(level: level) }
    }

    /// Lines that start `Global Quest`: the channel's announcements, and the
    /// refusal of a join.
    private mutating func observeAnnouncement(_ text: String) -> Disposition {
        guard let number = Self.number(in: text) else { return .ignored }
        if text.contains("has been declared for levels") {
            if let range = Self.levels(in: text) {
                add(.init(
                    number: number,
                    minLevel: range.lowerBound,
                    maxLevel: range.upperBound,
                    phase: .preparing
                ))
            }
        } else if text.contains("has now started") {
            if let index = joinable.firstIndex(where: { $0.number == number }) {
                joinable[index].phase = .running
            } else if let range = Self.levels(in: text) {
                // Announced before this connection: the start line goes to
                // the same players the declaration did.
                add(.init(
                    number: number,
                    minLevel: range.lowerBound,
                    maxLevel: range.upperBound,
                    phase: .running
                ))
            }
        } else if Self.endings.contains(where: text.contains) {
            remove(number)
        } else {
            return .ignored
        }
        return .observed
    }

    /// What ends the offer: won (and so extended), cancelled, over, a
    /// finisher in extended time, the game refusing your join
    /// ("Global Quest # 7755 quest is for levels 1 to 12 - …"), and
    /// "Global Quest # N has not yet started.", the `gq check` reply only a
    /// participant gets.
    private static let endings = [
        "has been won by", "will go into extended time", "is now over",
        "has been cancelled", "has completed Global Quest", "quest is for levels",
        "has not yet started"
    ]

    // MARK: - gq list

    /// Inside a `gq list` table:
    ///
    /// ```
    /// Num   Type              From  To  Status     Timer Players
    /// ----- ----------------- ---- ---- ---------- ----- -------
    ///  5520 25 to 199 wins      77   88 Preparing      3       0 ***
    ///  5519 200 Wins or more   156  170 Active        99       0
    /// ```
    ///
    /// `***` marks the ones you can join. The first line that isn't part of
    /// the table ends it, and the table replaces what was known.
    private mutating func observeListing(_ text: String) -> Disposition {
        if text.hasPrefix("-----") { return .listing }
        if let row = Self.row(text) {
            // Without `***`: joined already, or not for you.
            if row.joinable { listing?.append(row.quest) } else { settled.insert(row.quest.number) }
            return .listing
        }
        joinable = (listing ?? []).filter { $0.admits(level: level) }.sorted { $0.number < $1.number }
        listing = nil
        return observe(text)
    }

    /// One table row, or nil when `text` isn't one.
    static func row(_ text: String) -> (quest: JoinableGlobalQuest, joinable: Bool)? {
        let fields = text.split(separator: " ", omittingEmptySubsequences: true)
        let marked = fields.last == "***"
        let body = marked ? fields.dropLast() : fields[...]
        // Num, Type (several words), From, To, Status, Timer, Players.
        guard body.count >= 7, let number = Int(body[body.startIndex]) else { return nil }
        let tail = Array(body.suffix(5))
        guard let from = Int(tail[0]), let to = Int(tail[1]), Int(tail[3]) != nil, Int(tail[4]) != nil
        else { return nil }
        let phase: JoinableGlobalQuest.Phase
        switch tail[2] {
        case "Preparing": phase = .preparing
        case "Active": phase = .running
        case "Extended": return (.init(number: number, minLevel: from, maxLevel: to, phase: .running), false)
        default: return nil
        }
        return (.init(number: number, minLevel: from, maxLevel: to, phase: phase), marked)
    }

    // MARK: - Helpers

    private mutating func add(_ quest: JoinableGlobalQuest) {
        guard quest.admits(level: level), !settled.contains(quest.number) else { return }
        joinable.removeAll { $0.number == quest.number }
        joinable.append(quest)
        joinable.sort { $0.number < $1.number }
    }

    private mutating func remove(_ number: Int) {
        joinable.removeAll { $0.number == number }
        settled.insert(number)
    }

    /// The number after the first `# `.
    static func number(in text: String) -> Int? {
        guard let hash = text.range(of: "# ") else { return nil }
        let digits = text[hash.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }

    /// "levels A to B".
    static func levels(in text: String) -> ClosedRange<Int>? {
        guard let start = text.range(of: "levels ") else { return nil }
        let words = text[start.upperBound...].split(separator: " ", maxSplits: 3)
        guard words.count >= 3, words[1] == "to", let low = Int(words[0]) else { return nil }
        let high = Int(words[2].prefix { $0.isNumber })
        guard let high, low <= high else { return nil }
        return low...high
    }
}
