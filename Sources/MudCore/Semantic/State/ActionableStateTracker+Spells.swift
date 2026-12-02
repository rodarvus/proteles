import Foundation

/// Spells (S0b item 5, #84; `docs/plans/S0B_ITEM5_PROPOSAL.md`): the book
/// and affects from `{spellheaders}` lists, recoveries from `{recoveries}`,
/// kept current by the spellup tags. A change to spells alone reaches the UI
/// at most once a second (``liveRefresh``); plugins hear every one.
extension ActionableStateTracker {
    /// A `{spellheaders}` or `{recoveries}` list. A block holding any line
    /// that isn't a row is not a list: `help slist` prints an example
    /// `{recoveries}` block with `...` between its rows, and no real list
    /// has a stray line (§2.1).
    mutating func ingestSpellBlock(_ block: TagBlockCollector.Block, at date: Date) -> Change {
        switch block.feed {
        case .spellheaders:
            var rows: [(spell: Spell, seconds: Int)] = []
            rows.reserveCapacity(block.lines.count)
            for line in block.lines {
                guard let row = SpellRow.parse(line.text) else { return .none }
                rows.append(row)
            }
            guard state.spells.replace(with: rows, label: block.arguments, at: date) else { return .none }
        case .recoveries:
            var rows: [SpellRow.Recovery] = []
            for line in block.lines {
                guard let row = SpellRow.parseRecovery(line.text) else { return .none }
                rows.append(row)
            }
            state.spells.replaceRecoveries(with: rows, at: date)
        default:
            return .none
        }
        return Change(entities: [.spells])
    }

    /// One spellup tag line: `{affon}`, `{affoff}`, `{recon}`, `{recoff}`,
    /// `{sfail}` or `{skillgain}`.
    mutating func ingestSpellLine(_ text: String, feed: ActionableState.Feed, at date: Date) -> Change {
        let changed: Bool
        switch feed {
        case .affon, .recon:
            guard let numbers = SpellRow.numbers(afterMarkerIn: text, count: 2), numbers[1] >= 0
            else { return .none }
            state.spells.start(numbers[0], seconds: numbers[1], recovery: feed == .recon, at: date)
            changed = true
        case .affoff, .recoff:
            guard let numbers = SpellRow.numbers(afterMarkerIn: text, count: 1) else { return .none }
            changed = state.spells.end(numbers[0], recovery: feed == .recoff)
        case .sfail:
            // spell, target (0 self, 1 other), reason, recovery (-1: none).
            guard let numbers = SpellRow.numbers(afterMarkerIn: text, count: 4),
                  numbers[1] == 0 || numbers[1] == 1
            else { return .none }
            state.spells.failures[numbers[0]] = CastFailure(
                reason: CastFailureReason(rawValue: numbers[2]),
                atOther: numbers[1] == 1,
                recovery: numbers[3] < 0 ? nil : numbers[3],
                at: date
            )
            changed = true
        case .skillgain:
            guard let numbers = SpellRow.numbers(afterMarkerIn: text, count: 2) else { return .none }
            changed = state.spells.gain(numbers[0], practiced: numbers[1])
        default:
            changed = false
        }
        return changed ? Change(entities: [.spells]) : .none
    }
}
