import Foundation

/// The actionable-state model (S0b, GitHub #84; D-121, D-129): what exists
/// *now* and the handle each thing is acted on by. The durable, replaceable
/// half of the semantic layer, beside S0a's ephemeral events.
///
/// Item 1 is the frame: the feed table (`docs/plans/S0B_ITEM1_PROPOSAL.md`).
/// Each later item adds its entity's slot and a case to ``Entity``; item 2
/// adds ``occupants`` and the ``keywords`` they resolve through
/// (`docs/plans/S0B_ITEM2_PROPOSAL.md`).
///
/// ## Feed absent is not empty
///
/// The model never presents missing data as truth. Every entity reads its
/// feed's ``FeedStatus``: a feed not seen this connection means the entity
/// is *unknown*, while a feed that is seen and empty (a `{roomchars}` block
/// with no lines) means it *is* empty. S0b switches no feed on (D-123);
/// whatever the player's settings and plugins enable is what fills it.
///
/// ## Reference, don't copy
///
/// Room, vitals and status stay owned by `GMCPState` and the Mapper
/// (D-129). Item 3 names them: the owners hand their values in with each
/// packet (``OwnedState``), the model keeps them as given, and its
/// ``room``, ``exits``, ``vitals`` and ``combat`` are views over them
/// (`docs/plans/S0B_ITEM3_PROPOSAL.md`).
///
/// Item 4 adds ``items``: carried, worn and bag listings kept from the lists
/// someone else asks for and the game's `{invmon}` and `{invitem}` lines
/// (`docs/plans/S0B_ITEM4_PROPOSAL.md`).
///
/// Item 5 adds ``spells``: the spell book, affects, running recoveries and
/// each spell's last failure, from the `slist` lists someone else asks for
/// and the spellup tags (`docs/plans/S0B_ITEM5_PROPOSAL.md`).
///
/// Item 6 adds ``targets``: the quest's target from `comm.quest`, and the
/// campaign or GQ list Search-and-Destroy publishes, which S&D owns
/// (`docs/plans/S0B_ITEM6_PROPOSAL.md`).
///
/// Item 7 adds ``floorItems``: what lies on the floor, from `{roomobjs}`,
/// each item with ordered keyword candidates and the keyword
/// ``floorKeywords`` resolves it to (`docs/plans/S0B_ITEM7_PROPOSAL.md`).
public struct ActionableState: Sendable, Equatable {
    /// The feeds S0b reads, as a closed list.
    public enum Feed: String, CaseIterable, Sendable {
        /// Tag blocks: `{x}` … `{/x}`.
        /// `{recoveries}` is item 5's addition: the cooldown list `slist`
        /// prints after a full `{spellheaders}` list.
        case roomchars, roomobjs, invdata, eqdata, spellheaders, recoveries, scan
        /// Single tagged lines. `{invitem}` is item 4's addition: the row
        /// of an item added to your inventory or changed in place. The
        /// spellup tags are item 5's.
        case exits, invmon, invitem, affon, affoff, recon, recoff, sfail, skillgain
        // GMCP packages (raw values are the lowercased wire names).
        case roomInfo = "room.info"
        case charVitals = "char.vitals"
        case charStatus = "char.status"
        /// Item 6: the quest's lifecycle.
        case commQuest = "comm.quest"
        /// The output of whole-room `consider` commands, which have no tags.
        case consider
        /// Item 6: the campaign or GQ list Search-and-Destroy publishes.
        case searchAndDestroy = "S&D targets"

        /// How a feed arrives.
        public enum Kind: Sendable {
            case tagBlock, tagLine, gmcp
            /// Output of a command someone sent (``consider``), delimited by
            /// its own shape since it has no tags.
            case solicited
            /// What a plugin publishes (``searchAndDestroy``): it owns the
            /// data, and the model mirrors its last publish.
            case plugin
        }

        public var kind: Kind {
            switch self {
            case .roomchars, .roomobjs, .invdata, .eqdata, .spellheaders, .recoveries, .scan: .tagBlock
            case .exits, .invmon, .invitem, .affon, .affoff, .recon, .recoff, .sfail, .skillgain: .tagLine
            case .roomInfo, .charVitals, .charStatus, .commQuest: .gmcp
            case .consider: .solicited
            case .searchAndDestroy: .plugin
            }
        }

        /// The feed a tag marker name opens or carries, when it is one of
        /// S0b's (`roomchars` → `.roomchars`); `nil` for any other marker.
        public init?(marker: String) {
            guard let feed = Feed(rawValue: marker), feed.kind == .tagBlock || feed.kind == .tagLine
            else { return nil }
            self = feed
        }
    }

    /// One entity a consumer can be told changed. Items 3–7 add theirs.
    public enum Entity: Hashable, Sendable {
        /// ``ActionableState/occupants``: presence, names or their keywords.
        case occupants
        /// ``ActionableState/keywords`` or ``ActionableState/floorKeywords``:
        /// loaded on connect, or an override set or cleared.
        case keywords
        /// ``ActionableState/room``: another room, or the same room told
        /// differently.
        case room
        /// ``ActionableState/exits``: any exit, its door or a source's say.
        case exits
        /// ``ActionableState/vitals``: current values or maxima.
        case vitals
        /// ``ActionableState/combat``: the state, the enemy or its health.
        case combat
        /// ``ActionableState/items``: a list, an item moved, or a row.
        case items
        /// ``ActionableState/spells``: a list, an affect or recovery started
        /// or ended, a failure, or a practiced percentage.
        case spells
        /// ``ActionableState/targets``: the quest, or S&D's list.
        case targets
        /// ``ActionableState/floorItems``: another list, or an item's
        /// resolved keyword.
        case floorItems
    }

    /// Whether, and how, a feed has been seen this connection.
    public struct FeedStatus: Sendable, Equatable {
        /// When the feed was first seen this connection; `nil` while unseen.
        public var since: Date?
        /// Completed blocks (tag-block feeds), or completed runs (solicited
        /// feeds).
        public var blocks = 0
        /// Blocks dropped as incomplete (tag-block feeds only).
        public var incompleteBlocks = 0
        /// The most recent incomplete block, if any.
        public var lastIncomplete: TagBlockCollector.Drop?
        /// Lines, packets or publishes received this connection (tag-line,
        /// GMCP and plugin feeds only). The UI hears a new count at most every
        /// ``ActionableStateTracker/countRefresh``.
        public var arrivals = 0

        public init() {}

        public var isSeen: Bool {
            since != nil
        }
    }

    /// Every feed's status; a feed absent from the map has never been seen.
    public private(set) var feeds: [Feed: FeedStatus] = [:]

    /// Who and what is in the room; `nil` until `{roomchars}` or a name
    /// source has spoken this connection (unknown, not empty).
    public internal(set) var occupants: Occupants?

    /// The keywords named mobs resolve to: the player's overrides, then
    /// S&D's exceptions, then the guess. Loaded on connect; it survives a
    /// reset, since it isn't per-connection.
    public internal(set) var keywords = MobKeywordBook()

    /// `GMCPStateStore`'s state after the latest packet, as the store handed
    /// it in: never decoded or edited here. Read it through the named views;
    /// it's public for the fields S0b doesn't name (alignment, say).
    public internal(set) var gmcp = GMCPState()
    /// The Mapper's custom exits for a room, handed in with its `room.info`.
    var mapperExits: MapperExits?
    /// The last `{exits}` line that fitted the room it arrived in.
    var exitsLine: BoundExitsLine?
    /// What became of the `{exits}` lines this connection.
    public internal(set) var exitLines = ExitLineCounts()

    /// Your items and where each is (item 4): each listing `nil` until a
    /// list or `{invmon}` has spoken this connection.
    public internal(set) var items = Items()

    /// Your spell book and what is happening to it (item 5): each part `nil`
    /// until a list or a spellup tag has spoken this connection.
    public internal(set) var spells = Spells()

    /// What you are sent to kill (item 6): the quest's target and S&D's
    /// campaign or GQ list, each `nil` until its feed has spoken.
    public internal(set) var targets = Targets()

    /// What lies on the floor (item 7); `nil` until a `{roomobjs}` block has
    /// arrived this connection (unknown, not empty).
    public internal(set) var floorItems: FloorItems?

    /// The keywords floor items resolve to: the player's names, then
    /// `corpse`, then the first candidate. Loaded on connect; it survives a
    /// reset, since it isn't per-connection.
    public internal(set) var floorKeywords = FloorKeywordBook()

    public init() {}

    /// The status of `feed` (unseen when it has never arrived).
    public func status(of feed: Feed) -> FeedStatus {
        feeds[feed] ?? FeedStatus()
    }

    /// Record that `feed` arrived at `date`. Returns whether that changed
    /// anything — only the first sighting does.
    @discardableResult
    mutating func markSeen(_ feed: Feed, at date: Date) -> Bool {
        guard feeds[feed]?.since == nil else { return false }
        feeds[feed, default: FeedStatus()].since = date
        return true
    }

    /// Count one tag line or GMCP packet for `feed`. Returns whether it was
    /// the feed's first sighting.
    mutating func countArrival(_ feed: Feed, at date: Date) -> Bool {
        let first = markSeen(feed, at: date)
        feeds[feed, default: FeedStatus()].arrivals += 1
        return first
    }

    /// Count a completed block for `feed`.
    mutating func countBlock(_ feed: Feed, at date: Date) {
        markSeen(feed, at: date)
        feeds[feed, default: FeedStatus()].blocks += 1
    }

    /// Record a block dropped as incomplete.
    mutating func recordIncomplete(_ drop: TagBlockCollector.Drop) {
        markSeen(drop.feed, at: drop.at)
        feeds[drop.feed, default: FeedStatus()].incompleteBlocks += 1
        feeds[drop.feed, default: FeedStatus()].lastIncomplete = drop
    }
}
