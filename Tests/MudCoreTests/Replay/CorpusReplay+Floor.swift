import Foundation
@testable import MudCore

/// Item 7's floor pin and invariants for ``StateRecorder`` (S0b item 7, #84;
/// `docs/plans/S0B_ITEM7_PROPOSAL.md` §5). Each `{roomobjs}` block is read
/// here a second time, as its non-blank lines between the markers:
///
/// - **Invariants:** at each block's close, the model holds as many items
///   as the block has non-blank lines, and its list belongs to the room the
///   last `room.info` named (read independently from the JSON).
/// - **Pin:** list changes (not heartbeat repeats), and over those lists the
///   items, corpses, ambiguous items and items with no candidate.
extension StateRecorder {
    struct FloorPin: Codable, Equatable {
        var listChanges = 0
        var items = 0
        var corpses = 0
        var ambiguous = 0
        var noCandidates = 0
    }

    /// A list changed: count what it holds.
    mutating func countFloor() {
        guard let items = tracker.state.floorItems?.items else { return }
        floorPin.listChanges += 1
        floorPin.items += items.count
        floorPin.corpses += items.count(where: \.isCorpse)
        floorPin.ambiguous += items.count(where: \.isAmbiguous)
        floorPin.noCandidates += items.count { $0.candidates.isEmpty }
    }

    /// A block closed: the model's items against the block's non-blank
    /// lines, and its room against the last `room.info`.
    mutating func checkFloor(index: Int) {
        let expected = roomobjsLines.count { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let floor = tracker.state.floorItems else {
            floorViolations.append("\(index): no floor after a block of \(expected)")
            return
        }
        if floor.items.count != expected {
            floorViolations.append("\(index): items \(floor.items.count) ≠ independent \(expected)")
        }
        if floor.room != room {
            floorViolations.append("\(index): floor bound to room \(floor.room ?? -1), in \(room ?? -1)")
        }
    }
}
