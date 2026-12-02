import Foundation

/// One skill or spell as `slist` describes it (S0b item 5, #84;
/// `docs/plans/S0B_ITEM5_PROPOSAL.md`; `help slist`).
public struct Spell: Sendable, Equatable {
    /// The spell number: the id in `{affon}`, `{affoff}`, `{sfail}` and
    /// `{skillgain}` (`showskill`'s number).
    public let number: Int
    /// The name as `slist` sends it: `acid blast`, `adrenaline control`.
    public let name: String
    public let target: SpellTarget
    /// Percent practiced; `{skillgain}` moves it between lists.
    public internal(set) var practiced: Int
    /// The recovery (cooldown) this spell relies on, when it relies on one.
    public let recovery: Int?
    /// A skill rather than a spell (`slist`'s type 2).
    public let isSkill: Bool

    public init(
        number: Int,
        name: String,
        target: SpellTarget,
        practiced: Int,
        recovery: Int?,
        isSkill: Bool
    ) {
        self.number = number
        self.name = name
        self.target = target
        self.practiced = practiced
        self.recovery = recovery
        self.isSkill = isSkill
    }

    /// Practiced at all.
    public var isLearned: Bool {
        practiced > 0
    }
}

/// What a spell is cast at (`slist`'s target column, `help slist`).
public struct SpellTarget: RawRepresentable, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The spell decides (gate, …).
    public static let special = SpellTarget(rawValue: 0)
    public static let attack = SpellTarget(rawValue: 1)
    public static let spellup = SpellTarget(rawValue: 2)
    public static let selfOnly = SpellTarget(rawValue: 3)
    public static let object = SpellTarget(rawValue: 4)
    /// Extended or unique syntax.
    public static let other = SpellTarget(rawValue: 5)

    /// The help's name for the target; `nil` for a number it doesn't name.
    public var name: String? {
        ["special", "attack", "spellup", "self only", "object", "other"][safe: rawValue]
    }
}

/// Why a cast failed (`{sfail}`'s reason, `help spelltags`). Names come from
/// S0a's table, so the event and the state read a code the same way.
public struct CastFailureReason: RawRepresentable, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let alreadyAffected = CastFailureReason(rawValue: 2)
    public static let blockedByRecovery = CastFailureReason(rawValue: 3)
    public static let notEnoughMana = CastFailureReason(rawValue: 4)

    /// `already_affected`, `not_enough_mana`, …; `nil` for an undocumented
    /// code (7, or anything new), which is kept as its number.
    public var name: String? {
        AardwolfTags.castFailureReasons[rawValue]
    }
}

/// A spell's last failure (`{sfail}`).
public struct CastFailure: Sendable, Equatable {
    public let reason: CastFailureReason
    /// Cast at someone else rather than yourself.
    public let atOther: Bool
    /// The recovery that blocked it (reason 3).
    public let recovery: Int?
    public let at: Date
}

/// The rows of the `slist` blocks and the numbers of the spellup tags,
/// parsed in one pass over the bytes. Names never contain commas (6,447
/// lists, none did), so a row's name is what lies between its first comma
/// and the ones counted from the right.
enum SpellRow {
    /// A `{recoveries}` row.
    struct Recovery: Equatable {
        let number: Int
        let name: String
        /// Seconds left; 0 when it isn't running.
        let seconds: Int
    }

    /// A row split around its name.
    private struct Fields {
        let left: Substring.UTF8View
        let name: Substring.UTF8View
        /// The fields after the name, in order.
        let right: [Substring.UTF8View]
    }

    /// A `{spellheaders}` row, `SN,Name,target,duration,Pct,recovery,type`,
    /// and the seconds the affect has left (0 when it isn't on you).
    static func parse(_ text: String) -> (spell: Spell, seconds: Int)? {
        guard let fields = split(text.utf8[...], right: 5) else { return nil }
        let right = fields.right
        guard let number = ItemRow.unsigned(fields.left),
              let target = ItemRow.unsigned(right[0]),
              let seconds = ItemRow.unsigned(right[1]),
              let practiced = ItemRow.unsigned(right[2]),
              let recovery = ItemRow.signed(right[3]),
              let type = ItemRow.unsigned(right[4]), type == 1 || type == 2
        else { return nil }
        let spell = Spell(
            number: number,
            name: String(Substring(fields.name)),
            target: SpellTarget(rawValue: target),
            practiced: practiced,
            recovery: recovery < 0 ? nil : recovery,
            isSkill: type == 2
        )
        return (spell, seconds)
    }

    /// A `{recoveries}` row, `number,Name,seconds`.
    static func parseRecovery(_ text: String) -> Recovery? {
        guard let fields = split(text.utf8[...], right: 1),
              let number = ItemRow.unsigned(fields.left),
              let seconds = ItemRow.unsigned(fields.right[0])
        else { return nil }
        return Recovery(number: number, name: String(Substring(fields.name)), seconds: seconds)
    }

    /// The `count` comma-separated integers after a tag line's marker:
    /// `{sfail}72,0,2,-1` → `[72, 0, 2, -1]`.
    static func numbers(afterMarkerIn text: String, count: Int) -> [Int]? {
        let utf8 = text.utf8
        guard let close = utf8.firstIndex(of: UInt8(ascii: "}")) else { return nil }
        var out: [Int] = []
        out.reserveCapacity(count)
        var start = utf8.index(after: close)
        while true {
            let end = utf8[start...].firstIndex(of: comma) ?? utf8.endIndex
            guard let value = ItemRow.signed(utf8[start..<end]) else { return nil }
            out.append(value)
            guard end != utf8.endIndex else { break }
            start = utf8.index(after: end)
        }
        return out.count == count ? out : nil
    }

    /// The field before the first comma, the `right` fields after the last
    /// `right` commas (in order), and the non-empty name between them.
    private static func split(_ bytes: Substring.UTF8View, right count: Int) -> Fields? {
        guard let first = bytes.firstIndex(of: comma) else { return nil }
        let nameStart = bytes.index(after: first)
        var commas: [Substring.UTF8View.Index] = []
        commas.reserveCapacity(count)
        var index = bytes.endIndex
        while commas.count < count, index > nameStart {
            bytes.formIndex(before: &index)
            if bytes[index] == comma { commas.append(index) }
        }
        guard commas.count == count, commas[count - 1] > nameStart else { return nil }
        var right: [Substring.UTF8View] = []
        right.reserveCapacity(count)
        for (offset, comma) in commas.reversed().enumerated() {
            let end = offset + 1 < count ? commas[count - offset - 2] : bytes.endIndex
            right.append(bytes[bytes.index(after: comma)..<end])
        }
        return Fields(left: bytes[..<first], name: bytes[nameStart..<commas[count - 1]], right: right)
    }

    private static let comma = UInt8(ascii: ",")
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
