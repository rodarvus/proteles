import Foundation

/// Keeps ``ActionableState`` current from the inbound line stream and GMCP
/// (S0b item 1, #84). Pure: the engine holds one and feeds it at S0a's
/// seams, so state costs no actor hop (`docs/plans/S0B_ITEM1_PROPOSAL.md`).
///
/// Lines are ingested **raw**, before any gag and whatever scripts are
/// doing: state records what the game sent, and tag lines are hidden by the
/// norm (D-128's reasoning for structural events applies here too).
public struct ActionableStateTracker: Sendable {
    /// What one ingest changed.
    public struct Change: Sendable, Equatable {
        /// Publish a snapshot to the UI: anything in the state changed, feed
        /// status included. A change to vitals or combat alone waits for
        /// ``liveRefresh`` (S0b item 3).
        public var state = false
        /// The entities that changed: tell the native plugins, at once.
        /// Never set by a feed-status change alone.
        public var entities: Set<ActionableState.Entity> = []

        public static let none = Change()

        mutating func merge(_ other: Change) {
            state = state || other.state
            entities.formUnion(other.entities)
        }
    }

    /// How often a count-only change is published: a repeated tag line or
    /// GMCP packet bumps its feed's ``ActionableState/FeedStatus/arrivals``
    /// but reports a change only once this long has passed since the last
    /// one. Any other change publishes at once, carrying the counts with it.
    public static let countRefresh: TimeInterval = 5

    /// How often a change to vitals or combat alone is published to the UI:
    /// in combat they change about once a second, and a snapshot per packet
    /// is what stalled the window once (`GMCPStateModel`). Native plugins
    /// hear every change (S0b item 3 §6).
    public static let liveRefresh: TimeInterval = 1

    public internal(set) var state = ActionableState()
    private var collector = TagBlockCollector()
    /// Whole-room `consider` output being read (item 2).
    var considerWindow = ConsiderWindow()
    /// The room named lists are bound to: `room.info`'s num and zone.
    var room: (num: Int?, area: String?) = (nil, nil)
    /// A block or a consider window is open, so any line may change state.
    /// Stored, not computed: the engine reads it on every line through its
    /// actor property, and a stored field is read without copying the
    /// tracker (item 2's B6, `docs/plans/S0B_ITEM2_PROPOSAL.md` §9).
    public internal(set) var isReading = false
    /// When the last reported change happened, by the input's own clock.
    private var lastReported: Date?
    /// Arrivals (or `{exits}` lines) counted since the last reported change.
    var countsPending = false
    /// A vitals or combat change not yet published to the UI.
    private var livePending = false

    public init() {}

    /// Feed one inbound line. A line that is not a tag outside a block costs
    /// one first-byte check, one "is a block open" check and one "is a
    /// consider window open" check; a tag line is parsed once
    /// (``FeedMarker``) for both the collector and the tag-line feeds.
    public mutating func ingest(_ line: Line) -> Change {
        let marker = FeedMarker.parse(line.text)
        guard marker != nil || isReading else { return .none }
        defer { isReading = collector.isCollecting || considerWindow.isOpen }
        var change = Change()
        if considerWindow.isOpen, marker == nil {
            change.merge(ingestConsider(line))
        }
        guard marker != nil || collector.isCollecting else { return reported(change, at: line.timestamp) }
        let outcome = collector.ingest(line, marker: marker)
        if let drop = outcome.dropped {
            state.recordIncomplete(drop)
            change.state = true
        }
        if let block = outcome.completed {
            state.countBlock(block.feed, at: line.timestamp)
            change.state = true
            change.merge(ingestBlock(block, at: line.timestamp))
        }
        if let marker, marker.feed.kind == .tagLine, !marker.isClosing {
            change.state = countArrival(marker.feed, at: line.timestamp) || change.state
            switch marker.feed {
            case .exits: change.merge(ingestExitsLine(line.text))
            case .invmon, .invitem: change.merge(ingestItemLine(line.text, feed: marker.feed))
            case .affon, .affoff, .recon, .recoff, .sfail, .skillgain:
                change.merge(ingestSpellLine(line.text, feed: marker.feed, at: line.timestamp))
            default: break
            }
        }
        return reported(change, at: line.timestamp)
    }

    /// Feed one GMCP package with its payload: the arrival count, the
    /// owners' values the room, exits, vitals and combat name (S0b item 3),
    /// and for `room.info` the room named occupants are bound to.
    ///
    /// `owned` is what `GMCPStateStore` and the Mapper hand in with the
    /// packet; the session always passes it. Without it (tests, the corpus
    /// replay), the packet is decoded here by the store's own pure decoder.
    public mutating func ingest(
        gmcpPackage package: String,
        json: String,
        owned: OwnedState? = nil,
        at date: Date = Date()
    ) -> Change {
        let package = package.lowercased()
        var change = arrival(gmcpPackage: package, at: date)
        change.merge(ingestOwned(package: package, json: json, owned: owned))
        if package == "comm.quest" { change.merge(ingestQuest(json: json, at: date)) }
        return reported(change, at: date)
    }

    /// Feed one model Search-and-Destroy published (S0b item 6): its
    /// campaign or GQ list. Every publish counts as an arrival.
    public mutating func ingest(searchAndDestroy json: String, at date: Date = Date()) -> Change {
        var change = Change(state: countArrival(.searchAndDestroy, at: date))
        change.merge(ingestTargetList(json: json, at: date))
        return reported(change, at: date)
    }

    /// Feed `room.info`'s room number and zone. Leaving a room drops its
    /// named list.
    public mutating func ingest(room num: Int?, area: String?) -> Change {
        guard num != room.num || area != room.area else { return .none }
        room = (num, area)
        guard let named = state.occupants?.named, named.room != num else { return .none }
        state.occupants?.named = nil
        return Change(state: true, entities: [.occupants])
    }

    /// Whether `line` can change anything: a tag line, or any line while a
    /// block is open. The rest return ``Change/none`` from ``ingest(_:)``;
    /// the engine checks this first so they skip the probe as well.
    public func mayChange(on line: Line) -> Bool {
        line.text.utf8.first == UInt8(ascii: "{") || isReading
    }

    /// Feed one GMCP package name (the payload is the item that parses it).
    public mutating func ingest(gmcpPackage package: String, at date: Date = Date()) -> Change {
        reported(arrival(gmcpPackage: package, at: date), at: date)
    }

    /// Count a GMCP feed's packet; a change only on its first sighting.
    private mutating func arrival(gmcpPackage package: String, at date: Date) -> Change {
        guard let feed = ActionableState.Feed(rawValue: package.lowercased()), feed.kind == .gmcp
        else { return .none }
        return Change(state: countArrival(feed, at: date))
    }

    /// Forget everything (a fresh connection): every feed reads unseen. The
    /// keyword books stay: they aren't per-connection.
    public mutating func reset() {
        let keywords = state.keywords
        let floorKeywords = state.floorKeywords
        state = ActionableState()
        state.keywords = keywords
        state.floorKeywords = floorKeywords
        collector.reset()
        considerWindow.reset()
        room = (nil, nil)
        isReading = false
        lastReported = nil
        countsPending = false
        livePending = false
    }

    // MARK: - Arrival counts

    /// Count an arrival; returns whether it was the feed's first sighting.
    private mutating func countArrival(_ feed: ActionableState.Feed, at date: Date) -> Bool {
        countsPending = true
        return state.countArrival(feed, at: date)
    }

    /// `change`, also reporting pending counts once ``countRefresh`` has
    /// passed, and a pending vitals or combat change once ``liveRefresh``
    /// has. Every reported change carries both, so it clears them.
    private mutating func reported(_ change: Change, at date: Date) -> Change {
        var change = change
        let since = lastReported.map { date.timeIntervalSince($0) }
        if countsPending, let since, since >= Self.countRefresh { change.state = true }
        if !change.state, !change.entities.isDisjoint(with: Self.liveEntities) {
            livePending = true
        }
        if livePending, since.map({ $0 >= Self.liveRefresh }) ?? true { change.state = true }
        if change.state {
            lastReported = date
            countsPending = false
            livePending = false
        }
        return change
    }

    /// Entities that change about once a second in combat.
    /// Items join them (S0b item 4 Q5): a login sends ~29 `{invmon}` lines
    /// at once, and a `quaff` loop one per potion. Spells too (item 5 Q5):
    /// a spellup run sends an `{affon}` per spell within seconds.
    static let liveEntities: Set<ActionableState.Entity> = [.vitals, .combat, .items, .spells]
}
