import Foundation

/// Floor items (S0b item 7, #84; `docs/plans/S0B_ITEM7_PROPOSAL.md`): each
/// `{roomobjs}` block replaces the list, bound to the room `room.info` last
/// named (it arrives first in 681 of 689 recorded cases). The heartbeat
/// repeats the block unchanged, so an identical block in the same room is
/// recognised by its lines and costs no parse and reports nothing.
public extension ActionableStateTracker {
    /// Replace the floor keyword book (loaded on connect), re-resolving the
    /// floor's items.
    mutating func setFloorKeywordBook(_ book: FloorKeywordBook) -> Change {
        state.floorKeywords = book
        return refloored()
    }

    /// Set (or clear, with `nil`) the player's keyword for the floor item
    /// described as `description` in `area`.
    mutating func setFloorKeywordOverride(
        _ keyword: String?,
        for description: String,
        area: String
    ) -> Change {
        guard state.floorKeywords.setOverride(keyword, for: description, area: area) else { return .none }
        return refloored()
    }

    internal mutating func ingestFloorBlock(_ block: TagBlockCollector.Block, at date: Date) -> Change {
        let lines = block.lines.map(\.text)
        let isRepeat = state.floorItems
            .map { $0.lines == lines && $0.room == room.num && $0.area == room.area }
        if isRepeat == true { return .none }
        state.floorItems = FloorItems(
            lines: lines,
            room: room.num,
            area: room.area,
            since: date,
            book: state.floorKeywords
        )
        return Change(state: true, entities: [.floorItems])
    }

    /// The book changed: re-resolve the floor's keywords.
    private mutating func refloored() -> Change {
        var change = Change(state: true, entities: [.keywords])
        if state.floorItems?.resolve(with: state.floorKeywords) == true {
            change.entities.insert(.floorItems)
        }
        return change
    }
}
