import Foundation
@testable import MudCore

/// Item 5's pin and invariants for ``StateRecorder`` (S0b item 5, #84;
/// `docs/plans/S0B_ITEM5_PROPOSAL.md` §5). Lists and tags are read here a
/// second time, by prefix and by a regex shaped like the spellup plugins'
/// own, without the model's parsers:
///
/// - **Pin:** lists per kind, spellup tags per name, and at each list
///   whether the model kept current since the last one agrees with it (the
///   proposal's §2.2): affects over the spells the list covers, running
///   recoveries, and practiced percentages a `{skillgain}` moved.
/// - **Invariants:** a full list leaves the book holding exactly its rows;
///   a `{recoveries}` list leaves exactly its names; and a block with a
///   line that isn't a row leaves the spells as they were.
extension StateRecorder {
    struct SpellPin: Codable, Equatable {
        /// `full`, `learned`, `recoveries`, `unread` (other filters), and
        /// `rejected` (a block with a line that isn't a row).
        var lists: [String: Int] = [:]
        /// Spellup tags by name.
        var tags: [String: Int] = [:]
        /// `affects agree`, `recoveries first`, `practiced confirmed`, …
        var checks: [String: Int] = [:]
    }

    /// The spell list being read here a second time.
    struct SpellList {
        var recoveries: Bool
        var label: String
        var rows: [[String]] = []
        var stray = false
    }

    private static let spellRow = try? NSRegularExpression(
        pattern: #"^(\d+),([^,]+),(\d+),(\d+),(\d+),(-?\d+),([12])$"#
    )
    private static let recoveryRow = try? NSRegularExpression(pattern: #"^(\d+),([^,]+),(\d+)$"#)
    private static let tags = ["affon", "affoff", "recon", "recoff", "sfail", "skillgain"]

    private static func fields(_ text: String, _ regex: NSRegularExpression?) -> [String]? {
        let ns = text as NSString
        guard let match = regex?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return (1..<match.numberOfRanges).map { ns.substring(with: match.range(at: $0)) }
    }

    mutating func checkSpells(_ text: String, before: Spells, index: Int) {
        if var list = spellList {
            if text == (list.recoveries ? "{/recoveries}" : "{/spellheaders}") {
                spellList = nil
                closeSpellList(list, before: before, index: index)
            } else if text.hasPrefix("{") {
                spellList = nil // interrupted; item 1's invariant reports it
            } else {
                let row = Self.fields(text, list.recoveries ? Self.recoveryRow : Self.spellRow)
                if let row { list.rows.append(row) } else { list.stray = true }
                spellList = list
            }
            return
        }
        for name in ["spellheaders", "recoveries"] where Self.opens(text, name) {
            let label = String(text.dropFirst(name.count + 1).dropLast())
                .trimmingCharacters(in: .whitespaces)
            spellList = SpellList(recoveries: name == "recoveries", label: label)
            return
        }
        guard text.hasPrefix("{"), let tag = Self.tags.first(where: { text.hasPrefix("{\($0)}") })
        else { return }
        spellPin.tags[tag, default: 0] += 1
        if tag == "skillgain", let number = Int(text.dropFirst("{skillgain}".count).prefix { $0 != "," }) {
            gainedSinceList.insert(number)
        }
    }

    /// `{name}` or `{name label}`.
    private static func opens(_ text: String, _ name: String) -> Bool {
        text == "{\(name)}" || (text.hasPrefix("{\(name) ") && text.hasSuffix("}"))
    }

    private mutating func closeSpellList(_ list: SpellList, before: Spells, index: Int) {
        let after = tracker.state.spells
        if list.stray {
            spellPin.lists["rejected", default: 0] += 1
            if after != before {
                spellViolations.append("\(index): a block with a stray line changed spells")
            }
            return
        }
        if list.recoveries {
            closeRecoveries(list, before: before, after: after, index: index)
            return
        }
        let filter = ["learned", "affected", "recoveries"].contains(list.label) ? list.label : nil
        guard filter == nil || filter == "learned" else {
            spellPin.lists["unread", default: 0] += 1
            return
        }
        spellPin.lists[filter ?? "full", default: 0] += 1
        let covered = Set(list.rows.compactMap { Int($0[0]) })
        let listed = Set(list.rows.filter { $0[3] != "0" }.compactMap { Int($0[0]) })
        let verdict: String
        if before.book == nil {
            verdict = "first"
        } else {
            let kept = Set((before.affects?.endsAt ?? [:]).keys).intersection(covered)
            verdict = kept == listed ? "agree" : "disagree"
        }
        spellPin.checks["affects \(verdict)", default: 0] += 1
        for number in gainedSinceList {
            guard let row = list.rows.first(where: { Int($0[0]) == number }),
                  let kept = before.spell(number)?.practiced
            else { continue }
            let verdict = row[4] == String(kept) ? "confirmed" : "differs"
            spellPin.checks["practiced \(verdict)", default: 0] += 1
        }
        gainedSinceList = []
        if filter == nil, after.book?.spells.count != covered.count || after.book?.coverage != .full {
            spellViolations.append("\(index): full list of \(covered.count) rows → book of "
                + "\(after.book?.spells.count ?? -1)")
        }
    }

    private mutating func closeRecoveries(_ list: SpellList, before: Spells, after: Spells, index: Int) {
        spellPin.lists["recoveries", default: 0] += 1
        let running = Set(list.rows.filter { $0[2] != "0" }.compactMap { Int($0[0]) })
        let verdict: String = if before.recoveries?.isComplete == true {
            Set((before.recoveries?.endsAt ?? [:]).keys) == running ? "agree" : "disagree"
        } else {
            "first"
        }
        spellPin.checks["recoveries \(verdict)", default: 0] += 1
        if after.recoveryNames.count != Set(list.rows.map { $0[0] }).count {
            spellViolations.append("\(index): recoveries list of \(list.rows.count) rows → "
                + "\(after.recoveryNames.count) names")
        }
    }
}
