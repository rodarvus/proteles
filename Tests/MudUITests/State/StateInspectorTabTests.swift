import Foundation
@testable import MudCore
import MudUI
import Testing

/// The State inspector's tabs: every feed is shown on exactly one entity
/// tab, and the Feeds tab lists them all.
@Suite("StateInspectorTab")
struct StateInspectorTabTests {
    @Test("every feed is on exactly one entity tab")
    func everyFeedPlaced() {
        let placed = StateInspectorTab.entityTabs.flatMap(\.feeds)
        #expect(placed.count == ActionableState.Feed.allCases.count)
        #expect(Set(placed) == Set(ActionableState.Feed.allCases))
        #expect(StateInspectorTab.entityTabs == [.room, .character, .items, .spells, .targets])
    }

    @Test("the Feeds tab lists every feed")
    func feedsTab() {
        #expect(Set(StateInspectorTab.feeds.feeds) == Set(ActionableState.Feed.allCases))
        #expect(StateInspectorTab.feeds.feeds.count == ActionableState.Feed.allCases.count)
    }

    @Test("each tab lists GMCP first, then tag blocks, tag lines and command output")
    func order() {
        #expect(StateInspectorTab.room.feeds == [.roomInfo, .roomchars, .roomobjs, .scan, .exits, .consider])
        #expect(StateInspectorTab.character.feeds == [.charVitals, .charStatus])
        #expect(StateInspectorTab.items.feeds == [.invdata, .eqdata, .invmon, .invitem])
        #expect(StateInspectorTab.spells.feeds == [
            .spellheaders, .recoveries, .affon, .affoff, .recon, .recoff, .sfail, .skillgain
        ])
        #expect(StateInspectorTab.targets.feeds == [.commQuest, .searchAndDestroy])
    }

    @Test("a tab's feed rows are its own feeds, in its order")
    func rows() {
        let rows = StateInspectorFeedRow.rows(for: ActionableState(), feeds: StateInspectorTab.items.feeds)
        #expect(rows.map(\.feed) == [.invdata, .eqdata, .invmon, .invitem])
        #expect(rows.map(\.name) == ["{invdata}", "{eqdata}", "{invmon}", "{invitem}"])
    }
}
