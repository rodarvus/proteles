import Foundation

/// Your spell book and what is happening to it now (S0b item 5, #84;
/// `docs/plans/S0B_ITEM5_PROPOSAL.md`): every skill and spell `slist`
/// names, the affects on you, the recoveries (cooldowns) running, and why
/// each spell last failed.
///
/// The model sends nothing. It fills from whatever `slist` someone else
/// asks for, and is kept current between lists by the spellup tags:
///
/// - A full `{spellheaders}` list (no filter word, or a label such as
///   `hsp`) replaces the book and the affects. A `learned` list updates the
///   rows it names and marks every other known row unpracticed, and replaces
///   affects only for the spells it lists (§4 Q4).
/// - A `{recoveries}` list replaces the recoveries.
/// - `{affon}`/`{affoff}` and `{recon}`/`{recoff}` add and remove affects
///   and running recoveries; `{sfail}` records a spell's last failure;
///   `{skillgain}` moves one row's practiced percentage.
///
/// The model doesn't tick: it keeps when an affect or recovery ends, and
/// entries leave on their `off` tag or a list, not when the time passes.
public struct Spells: Sendable, Equatable {
    /// How much of the skill table the book holds.
    public enum Coverage: Sendable, Equatable {
        /// Every skill and spell, practiced or not: a list with no filter.
        case full
        /// Only what you have practiced: `slist learned` lists, and no full
        /// one yet.
        case learned
    }

    /// The spells `slist` named, by number.
    public struct Book: Sendable, Equatable {
        public internal(set) var spells: [Int: Spell] = [:]
        public internal(set) var coverage: Coverage
        /// When a list last replaced or updated it.
        public internal(set) var listedAt: Date
        /// Lists received this connection, full or learned.
        public internal(set) var lists = 0
    }

    /// Things running out at a known time, by number: the affects on you,
    /// or the recoveries running.
    public struct Timers: Sendable, Equatable {
        /// When each ends: the line's time plus the seconds it was given.
        public internal(set) var endsAt: [Int: Date] = [:]
        /// When a list last replaced it whole; `nil` while it holds only
        /// what the tags (or a `learned` list) have named (partial).
        public internal(set) var listedAt: Date?

        /// Started from a whole list, and kept current since.
        public var isComplete: Bool {
            listedAt != nil
        }
    }

    /// `nil` until a `{spellheaders}` list has arrived this connection.
    public internal(set) var book: Book?
    /// `nil` until a list or `{affon}`/`{affoff}` has spoken.
    public internal(set) var affects: Timers?
    /// `nil` until `{recoveries}` or `{recon}`/`{recoff}` has spoken.
    public internal(set) var recoveries: Timers?
    /// Each recovery's name, from the last `{recoveries}` list.
    public internal(set) var recoveryNames: [Int: String] = [:]
    /// Each spell's last failure; never cleared (§4 Q3).
    public internal(set) var failures: [Int: CastFailure] = [:]

    public init() {}

    /// The spell numbered `number`, when a list has named it.
    public func spell(_ number: Int) -> Spell? {
        book?.spells[number]
    }

    /// Learned attack spells and skills, by name.
    public var attacks: [Spell] {
        learned { $0.target == .attack }
    }

    /// Learned spellups (target 2), by name.
    public var spellups: [Spell] {
        learned { $0.target == .spellup }
    }

    private func learned(where include: (Spell) -> Bool) -> [Spell] {
        (book.map { Array($0.spells.values) } ?? []).filter { $0.isLearned && include($0) }
            .sorted { $0.name < $1.name }
    }
}

// MARK: - Keeping current

extension Spells {
    /// The marker words `help slist` documents as filters. Any other word
    /// is a label someone chose, echoed into the marker of a full list.
    static let filters: Set<String> = ["learned", "affected", "recoveries"]

    /// A `{spellheaders}` list. Returns whether it is one the model reads:
    /// `affected` and `recoveries` lists aren't (no recording has either;
    /// structural only).
    mutating func replace(
        with rows: [(spell: Spell, seconds: Int)],
        label: String,
        at date: Date
    ) -> Bool {
        let filter = Self.filters.contains(label) ? label : nil
        guard filter == nil || filter == "learned" else { return false }
        let listed = Dictionary(rows.map { ($0.spell.number, $0.spell) }) { first, _ in first }
        let ends = Dictionary(rows.compactMap { row in
            row.seconds > 0 ? (row.spell.number, date.addingTimeInterval(TimeInterval(row.seconds))) : nil
        }) { first, _ in first }
        var book = book ?? Book(coverage: filter == nil ? .full : .learned, listedAt: date)
        if filter == nil || book.coverage == .learned {
            book.spells = listed
            book.coverage = filter == nil ? .full : .learned
        } else {
            for number in book.spells.keys where listed[number] == nil {
                book.spells[number]?.practiced = 0
            }
            book.spells.merge(listed) { _, new in new }
        }
        book.listedAt = date
        book.lists += 1
        self.book = book
        var affects = affects ?? Timers()
        if filter == nil {
            affects = Timers(endsAt: ends, listedAt: date)
        } else {
            for number in listed.keys {
                affects.endsAt[number] = ends[number]
            }
        }
        self.affects = affects
        return true
    }

    /// A `{recoveries}` list.
    mutating func replaceRecoveries(with rows: [SpellRow.Recovery], at date: Date) {
        recoveryNames = Dictionary(rows.map { ($0.number, $0.name) }) { first, _ in first }
        let ends = rows.compactMap { row in
            row.seconds > 0 ? (row.number, date.addingTimeInterval(TimeInterval(row.seconds))) : nil
        }
        recoveries = Timers(endsAt: Dictionary(ends) { first, _ in first }, listedAt: date)
    }

    /// `{affon}spell,seconds` or `{recon}recovery,seconds`.
    mutating func start(_ number: Int, seconds: Int, recovery: Bool, at date: Date) {
        var timers = (recovery ? recoveries : affects) ?? Timers()
        timers.endsAt[number] = date.addingTimeInterval(TimeInterval(seconds))
        if recovery { recoveries = timers } else { affects = timers }
    }

    /// `{affoff}spell` or `{recoff}recovery`. Returns whether it held it.
    mutating func end(_ number: Int, recovery: Bool) -> Bool {
        if recovery {
            return recoveries?.endsAt.removeValue(forKey: number) != nil
        }
        return affects?.endsAt.removeValue(forKey: number) != nil
    }

    /// `{skillgain}spell,percent`. Returns whether a known row moved.
    mutating func gain(_ number: Int, practiced: Int) -> Bool {
        guard let spell = book?.spells[number], spell.practiced != practiced else { return false }
        book?.spells[number]?.practiced = practiced
        return true
    }
}
