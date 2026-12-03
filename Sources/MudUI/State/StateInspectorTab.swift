import MudCore

/// The State inspector's tabs: one per group of entities, and an overview
/// of every feed. Each entity tab ends with the feeds it is built from, so
/// an unknown entity and the feed it waits for are on the same page. Pure,
/// so the placement of every feed is tested without a view.
public enum StateInspectorTab: String, CaseIterable, Sendable {
    /// The room, its exits and its occupants (floor items join in item 7).
    case room
    /// Vitals and combat.
    case character
    /// Carried, worn, bags and portals.
    case items
    /// The book, affects, recoveries and failures.
    case spells
    /// The quest, and S&D's campaign or GQ list.
    case targets
    /// Every feed, grouped by the tab it feeds.
    case feeds

    public var title: String {
        switch self {
        case .room: "Room"
        case .character: "Character"
        case .items: "Items"
        case .spells: "Spells"
        case .targets: "Targets"
        case .feeds: "Feeds"
        }
    }

    public var systemImage: String {
        switch self {
        case .room: "door.left.hand.open"
        case .character: "heart.text.square"
        case .items: "bag"
        case .spells: "sparkles"
        case .targets: "scope"
        case .feeds: "antenna.radiowaves.left.and.right"
        }
    }

    /// The tabs that show entities, in order: the Feeds tab groups by these.
    public static let entityTabs: [Self] = allCases.filter { $0 != .feeds }

    /// The entity tab a feed is shown on. Exhaustive, so a new feed can't
    /// be left off the inspector.
    public static func tab(for feed: ActionableState.Feed) -> Self {
        switch feed {
        case .roomInfo, .exits, .roomchars, .consider, .scan, .roomobjs: .room
        case .charVitals, .charStatus: .character
        case .invdata, .eqdata, .invmon, .invitem: .items
        case .spellheaders, .recoveries, .affon, .affoff, .recon, .recoff, .sfail, .skillgain: .spells
        case .commQuest, .searchAndDestroy: .targets
        }
    }

    /// The feeds this tab lists: its own on an entity tab, all on Feeds.
    /// GMCP first, then tag blocks, tag lines, command output and plugin
    /// publishes, each in the model's order (a stable sort).
    public var feeds: [ActionableState.Feed] {
        let own = self == .feeds ? ActionableState.Feed.allCases : ActionableState.Feed.allCases.filter {
            Self.tab(for: $0) == self
        }
        return own.enumerated()
            .sorted { (Self.rank($0.element.kind), $0.offset) < (Self.rank($1.element.kind), $1.offset) }
            .map(\.element)
    }

    private static func rank(_ kind: ActionableState.Feed.Kind) -> Int {
        switch kind {
        case .gmcp: 0
        case .tagBlock: 1
        case .tagLine: 2
        case .solicited: 3
        case .plugin: 4
        }
    }
}
