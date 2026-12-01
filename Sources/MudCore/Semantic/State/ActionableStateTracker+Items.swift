import Foundation

/// Items (S0b item 4, #84; `docs/plans/S0B_ITEM4_PROPOSAL.md`): full lists
/// from the `{invdata}`, `{invdata <bag>}` and `{eqdata}` blocks, kept
/// current by `{invmon}` and `{invitem}`. A change to items alone reaches
/// the UI at most once a second (``liveRefresh``); plugins hear every one.
extension ActionableStateTracker {
    /// A full list replaces its listing. Every list reports a change, even
    /// one listing what the model already held: the listing's time and
    /// count move, and a consumer that asked for the list hears it arrive.
    mutating func ingestItemBlock(_ block: TagBlockCollector.Block, at date: Date) -> Change {
        let list = block.lines.compactMap { ItemRow.parse($0.text) }
        switch block.feed {
        case .invdata where block.arguments.isEmpty:
            state.items.replaceCarried(with: list, at: date)
        case .invdata:
            // `invdata <bag objectid>`; any other argument (`ansi`) isn't a
            // list the model reads.
            guard let bag = ItemRow.unsigned(block.arguments.utf8[...]) else { return .none }
            state.items.replaceContents(of: bag, with: list, at: date)
        case .eqdata where block.arguments.isEmpty:
            state.items.replaceWorn(with: list, at: date)
        default:
            return .none
        }
        return Change(entities: [.items])
    }

    /// One `{invmon}` or `{invitem}` line.
    mutating func ingestItemLine(_ text: String, feed: ActionableState.Feed) -> Change {
        let changed = switch feed {
        case .invmon: InvmonLine.parse(text).map { state.items.apply($0) } ?? false
        case .invitem: ItemRow.parse(afterMarkerIn: text).map { state.items.apply(row: $0) } ?? false
        default: false
        }
        return changed ? Change(entities: [.items]) : .none
    }
}
