import Foundation
import MudCore
import SwiftUI

/// The State inspector (S0b item 1, #84): a read-only view of the live
/// actionable-state model, so the player can verify each S0b entity in play.
/// A debugging surface, not a lens; it enables no feed (#87 owns that).
/// One tab per group of entities (``StateInspectorTab``), each ending with
/// the feeds it is built from, and a Feeds tab with every feed: occupants
/// from item 2; room, exits, vitals and combat from item 3; items from item
/// 4; spells from item 5; targets from item 6; floor items from item 7.
public struct StateInspectorView: View {
    private let model: ActionableStateModel
    /// The tab last shown, so the window reopens where you left it.
    @AppStorage("stateInspectorTab") private var selectedTab = StateInspectorTab.room

    public init(model: ActionableStateModel) {
        self.model = model
    }

    public var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(StateInspectorTab.allCases, id: \.self) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .tag(tab)
            }
        }
    }

    private func page(_ tab: StateInspectorTab) -> some View {
        let state = model.state
        return Form {
            switch tab {
            case .room:
                StateInspectorRoomSections(state: state)
                StateInspectorOccupantsSection(occupants: state.occupants)
                StateInspectorFloorSection(floor: state.floorItems)
            case .character:
                StateInspectorVitalsSection(state: state)
            case .items:
                StateInspectorItemsSection(items: state.items)
            case .spells:
                StateInspectorSpellsSection(spells: state.spells)
            case .targets:
                StateInspectorTargetsSections(targets: state.targets)
            case .feeds:
                ForEach(StateInspectorTab.entityTabs, id: \.self) { group in
                    StateInspectorFeedsSection(
                        state: state,
                        feeds: group.feeds,
                        title: group.title,
                        showsFooter: group == StateInspectorTab.entityTabs.last
                    )
                }
            }
            if tab != .feeds {
                StateInspectorFeedsSection(state: state, feeds: tab.feeds, title: "Feeds")
            }
        }
        .formStyle(.grouped)
    }
}

/// A list of feeds and what the game has sent on each this connection.
struct StateInspectorFeedsSection: View {
    let state: ActionableState
    let feeds: [ActionableState.Feed]
    let title: String
    /// The Feeds tab explains once, under its last group.
    var showsFooter = true

    var body: some View {
        Section {
            ForEach(StateInspectorFeedRow.rows(for: state, feeds: feeds), id: \.feed) { row in
                LabeledContent {
                    VStack(alignment: .trailing) {
                        Text(row.status)
                            .foregroundStyle(row.isSeen ? .primary : .secondary)
                        if let warning = row.warning {
                            Text(warning).font(.caption).foregroundStyle(.orange)
                        }
                    }
                } label: {
                    Text(row.name).font(.body.monospaced())
                    Text(row.kind)
                }
            }
        } header: {
            Text(title)
        } footer: {
            if showsFooter {
                Text("What the game has sent this connection. A feed that is not seen leaves "
                    + "its entities unknown, never empty. Proteles doesn't switch feeds on here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// One feed as the inspector lists it. Pure, so it is tested without a view.
public struct StateInspectorFeedRow: Sendable, Equatable {
    public let feed: ActionableState.Feed
    /// `{roomchars}`, `room.info`, `consider`.
    public let name: String
    /// "Tag block", "Tag line", "GMCP", "Command output".
    public let kind: String
    /// "Not seen this connection", or "Since 18:49:36" plus the block count
    /// (tag blocks), the lines or packets received (tag lines, GMCP), or the
    /// runs read (command output).
    public let status: String
    public let isSeen: Bool
    /// The most recent incomplete block, when there is one.
    public let warning: String?

    /// The rows for `feeds` (every feed, in the model's order, by default).
    public static func rows(
        for state: ActionableState,
        feeds: [ActionableState.Feed] = ActionableState.Feed.allCases,
        timeZone: TimeZone = .current
    ) -> [Self] {
        feeds.map { feed in
            let status = state.status(of: feed)
            return Self(
                feed: feed,
                name: feed.kind == .tagBlock || feed.kind == .tagLine ? "{\(feed.rawValue)}" : feed.rawValue,
                kind: kindText(feed.kind),
                status: statusText(status, kind: feed.kind, timeZone: timeZone),
                isSeen: status.isSeen,
                warning: status.lastIncomplete.map { drop in
                    "\(status.incompleteBlocks) incomplete; last \(drop.reason.rawValue) "
                        + "after \(drop.lineCount) lines at \(time(drop.at, timeZone: timeZone))"
                }
            )
        }
    }

    private static func kindText(_ kind: ActionableState.Feed.Kind) -> String {
        switch kind {
        case .tagBlock: "Tag block"
        case .tagLine: "Tag line"
        case .gmcp: "GMCP"
        case .solicited: "Command output"
        case .plugin: "Plugin"
        }
    }

    private static func statusText(
        _ status: ActionableState.FeedStatus,
        kind: ActionableState.Feed.Kind,
        timeZone: TimeZone
    ) -> String {
        guard let since = status.since else { return "Not seen this connection" }
        let seen = "Since \(time(since, timeZone: timeZone))"
        switch kind {
        case .tagBlock: return "\(seen) · \(count(status.blocks, "block"))"
        case .tagLine: return "\(seen) · \(count(status.arrivals, "line"))"
        case .gmcp: return "\(seen) · \(count(status.arrivals, "packet"))"
        case .solicited: return "\(seen) · \(count(status.blocks, "run"))"
        case .plugin: return "\(seen) · \(count(status.arrivals, "publish"))"
        }
    }

    /// "1 block", "1,234 lines".
    private static func count(_ value: Int, _ noun: String) -> String {
        "\(value.formatted()) \(value == 1 ? noun : noun.hasSuffix("sh") ? noun + "es" : noun + "s")"
    }

    private static func time(_ date: Date, timeZone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
