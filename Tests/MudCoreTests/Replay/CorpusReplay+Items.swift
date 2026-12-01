import Foundation
@testable import MudCore

/// Item 4's pin and invariant for ``StateRecorder`` (S0b item 4, #84;
/// `docs/plans/S0B_ITEM4_PROPOSAL.md` §5). Lists and `{invmon}` lines are
/// read here a second time, by prefix and by Inventory Serials' former
/// regex, without the model's parsers:
///
/// - **Pin:** full lists per kind, `{invmon}` lines per action, and at each
///   list whether the model kept current since the last one agrees with it
///   (the proposal's §2.3), or had no complete listing to compare.
/// - **Invariant:** for every carried list, Inventory Serials rendering the
///   model's list equals it rendering the block's rows as it did before S0b
///   item 4, with its own regex.
extension StateRecorder {
    struct ItemPin: Codable, Equatable {
        /// `carried`, `bag`, `worn`.
        var lists: [String: Int] = [:]
        /// `{invmon}` lines by action number.
        var invmon: [String: Int] = [:]
        var invitem = 0
        /// `carried agree`, `bag disagree`, `worn first`, …
        var checks: [String: Int] = [:]
    }

    /// Inventory Serials' row regex before item 4.
    private static let formerRow = try? NSRegularExpression(
        pattern: #"^\s*(\d+),(\w*),(.+),(\d+),(\d+),([01]),(-?\d+),(-?\d+)"#
    )

    /// A row as Inventory Serials read it before item 4: id, flags, name,
    /// level; the other fields don't reach its output.
    private static func formerParse(_ text: String) -> Item? {
        let ns = text as NSString
        guard let match = formerRow?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let id = Int(ns.substring(with: match.range(at: 1))),
              let level = Int(ns.substring(with: match.range(at: 4)))
        else { return nil }
        return Item(
            objectID: id,
            flags: ns.substring(with: match.range(at: 2)),
            name: ns.substring(with: match.range(at: 3)),
            level: level,
            type: ItemType(rawValue: 0),
            isUnique: false,
            wearSlot: nil,
            timer: nil
        )
    }

    mutating func checkItems(_ text: String, before: Items, index: Int) {
        if var list = itemList {
            if text == "{/invdata}" || text == "{/eqdata}" {
                itemList = nil
                closeList(list.kind, rows: list.rows, before: before, index: index)
            } else if text.hasPrefix("{") {
                itemList = nil // interrupted; item 1's invariant reports it
            } else {
                list.rows.append(text)
                itemList = list
            }
            return
        }
        let bag = text.hasPrefix("{invdata ") && text.hasSuffix("}")
            ? Int(text.dropFirst("{invdata ".count).dropLast()) : nil
        if text == "{invdata}" {
            itemList = ("carried", [])
        } else if let bag {
            itemList = ("bag \(bag)", [])
        } else if text == "{eqdata}" {
            itemList = ("worn", [])
        } else if text.hasPrefix("{invmon}") {
            let action = text.dropFirst("{invmon}".count).prefix { $0 != "," }
            itemPin.invmon[String(action), default: 0] += 1
        } else if text.hasPrefix("{invitem}") {
            itemPin.invitem += 1
        }
    }

    private mutating func closeList(_ kind: String, rows: [String], before: Items, index: Int) {
        let listed = rows.compactMap(Self.formerParse)
        let ids = Set(listed.map(\.objectID))
        let label = kind.hasPrefix("bag") ? "bag" : kind
        itemPin.lists[label, default: 0] += 1
        let kept: Set<Int>? = switch label {
        case "carried": before.carried.flatMap { $0.isComplete ? Set($0.objectIDs) : nil }
        case "worn": before.worn.flatMap { $0.isComplete ? Set($0.slots.values) : nil }
        default: Int(kind.dropFirst(4)).flatMap { before.bags[$0] }
            .flatMap { $0.isComplete ? Set($0.objectIDs) : nil }
        }
        let verdict = kept.map { $0 == ids ? "agree" : "disagree" } ?? "first"
        itemPin.checks["\(label) \(verdict)", default: 0] += 1
        guard label == "carried" else { return }
        let items = tracker.state.items
        let model = InventorySerials.render(items: items.items(in: items.carried))
        let former = InventorySerials.render(items: listed)
        if model != former {
            itemViolations.append("\(index): Inventory Serials from the model ≠ from the block "
                + "(\(model.count) vs \(former.count) lines)")
        }
    }
}
