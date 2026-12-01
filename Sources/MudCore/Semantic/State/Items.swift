import Foundation

/// Your items and where each one is (S0b item 4, #84;
/// `docs/plans/S0B_ITEM4_PROPOSAL.md`): carried, worn in a slot, or inside a
/// bag you carry. Portals and containers are views, not separate lists.
///
/// The model sends nothing. It fills from whatever `invdata`, `eqdata` and
/// `invdata <bag>` someone else asks for, and is kept current between those
/// lists by the game's `{invmon}` and `{invitem}` lines:
///
/// - A full list replaces its listing, so an invisible item the game leaves
///   out of a list leaves the listing (§4 Q2).
/// - `{invmon}` moves an item between listings. One that leaves your
///   inventory takes a listed bag's contents with it, as dinv does.
/// - `{invitem}` names an item, or updates one in place (`keep`).
///
/// Keyring and vault contents are not modelled: an item put on the keyring
/// or in the vault leaves your inventory.
public struct Items: Sendable, Equatable {
    /// The objectids in one place, in the order the game listed them, then
    /// in the order `{invmon}` brought them.
    public struct Listing: Sendable, Equatable {
        public internal(set) var objectIDs: [Int] = []
        /// When a full list last replaced it; `nil` while it holds only what
        /// `{invmon}` has named (partial).
        public internal(set) var listedAt: Date?
        /// Full lists received this connection.
        public internal(set) var lists = 0

        /// Started from a full list, and kept current since.
        public var isComplete: Bool {
            listedAt != nil
        }
    }

    /// What you wear, by slot.
    public struct Worn: Sendable, Equatable {
        public internal(set) var slots: [WearSlot: Int] = [:]
        /// When an `eqdata` last replaced it; `nil` while it holds only the
        /// slots `{invmon}` has named. A login that reconnects sends no
        /// `{invmon}` for worn items, so only an `eqdata` makes it complete.
        public internal(set) var listedAt: Date?
        public internal(set) var lists = 0

        public var isComplete: Bool {
            listedAt != nil
        }
    }

    /// Where an item is.
    public enum Location: Sendable, Equatable, Hashable {
        case carried
        case worn(WearSlot)
        /// Inside the bag with this objectid.
        case inside(Int)
    }

    /// A portal and where it is.
    public struct Portal: Sendable, Equatable {
        public let item: Item
        public let location: Location
    }

    /// Each located item's row, when a list or `{invitem}` has named it.
    public internal(set) var rows: [Int: Item] = [:]
    /// Where each item is. An item whose row isn't known yet is still here,
    /// by objectid.
    public internal(set) var locations: [Int: Location] = [:]
    /// `nil` until a list or `{invmon}` has said anything about it.
    public internal(set) var carried: Listing?
    public internal(set) var worn: Worn?
    /// Each bag's contents, for the bags a list or `{invmon}` has named.
    public internal(set) var bags: [Int: Listing] = [:]
    /// The latest `{invitem}` for an item not yet located: the game sends
    /// one just before every item it adds to your inventory.
    var pending: Item?

    public init() {}

    /// The item with `objectID`, when its row is known.
    public func item(_ objectID: Int) -> Item? {
        rows[objectID]
    }

    /// The items of `listing` whose rows are known, in order.
    public func items(in listing: Listing?) -> [Item] {
        listing?.objectIDs.compactMap { rows[$0] } ?? []
    }

    /// A bag's contents; `nil` when nothing has said what's in it.
    public func contents(of bag: Int) -> Listing? {
        bags[bag]
    }

    /// Carried bags (type 11) whose rows are known.
    public var containers: [Item] {
        items(in: carried).filter { $0.type == .container }
    }

    /// Portals (type 20) wherever they are: carried, in the portal slot, or
    /// in a bag. Carried first, then worn, then bags by objectid.
    public var portals: [Portal] {
        var out = items(in: carried).filter { $0.type == .portal }
            .map { Portal(item: $0, location: .carried) }
        for (slot, id) in (worn?.slots ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let item = rows[id], item.type == .portal else { continue }
            out.append(Portal(item: item, location: .worn(slot)))
        }
        for bag in bags.keys.sorted() {
            for item in items(in: bags[bag]) where item.type == .portal {
                out.append(Portal(item: item, location: .inside(bag)))
            }
        }
        return out
    }
}

// MARK: - Keeping current

extension Items {
    /// A full carried list, worn list or bag list replaces its listing.
    /// What it no longer lists is forgotten, with any listed contents.
    mutating func replaceCarried(with list: [Item], at date: Date) {
        let old = carried?.objectIDs ?? []
        carried = replaced(carried, by: list, at: date)
        place(list, at: { _ in .carried }, replacing: old, where: { $0 == .carried })
    }

    mutating func replaceContents(of bag: Int, with list: [Item], at date: Date) {
        let old = bags[bag]?.objectIDs ?? []
        bags[bag] = replaced(bags[bag], by: list, at: date)
        place(list, at: { _ in .inside(bag) }, replacing: old, where: { $0 == .inside(bag) })
    }

    /// A row with no slot can't be placed; `eqdata` always sends one.
    mutating func replaceWorn(with list: [Item], at date: Date) {
        let list = list.filter { $0.wearSlot != nil }
        var listing = worn ?? Worn()
        let old = Array(listing.slots.values)
        listing.slots = [:]
        for item in list {
            if let slot = item.wearSlot { listing.slots[slot] = item.objectID }
        }
        listing.listedAt = date
        listing.lists += 1
        worn = listing
        place(list, at: { .worn($0.wearSlot ?? .portal) }, replacing: old, where: Self.isWorn)
    }

    private static func isWorn(_ location: Location) -> Bool {
        if case .worn = location { return true }
        return false
    }

    private func replaced(_ listing: Listing?, by list: [Item], at date: Date) -> Listing {
        var listing = listing ?? Listing()
        listing.objectIDs = list.map(\.objectID)
        listing.listedAt = date
        listing.lists += 1
        return listing
    }

    /// Locate a list's items (out of any other listing they were in), and
    /// forget what the listing held before that the list leaves out.
    private mutating func place(
        _ list: [Item],
        at location: (Item) -> Location,
        replacing old: [Int],
        where wasHere: (Location) -> Bool
    ) {
        let listed = Set(list.lazy.map(\.objectID))
        for id in old where !listed.contains(id) {
            if let current = locations[id], wasHere(current) { forget(id, unlisted: true) }
        }
        for item in list {
            let destination = location(item)
            if let current = locations[item.objectID], current != destination, !wasHere(current) {
                unlist(item.objectID, from: current)
            }
            locations[item.objectID] = destination
            rows[item.objectID] = item
        }
    }

    /// An `{invitem}` row: the item's row if it's located, else held for the
    /// `{invmon}` that adds it. Returns whether the model changed.
    mutating func apply(row: Item) -> Bool {
        guard locations[row.objectID] != nil else {
            pending = row
            return false
        }
        guard rows[row.objectID] != row else { return false }
        rows[row.objectID] = row
        return true
    }

    /// One `{invmon}` line. Returns whether the model changed.
    mutating func apply(_ line: InvmonLine) -> Bool {
        let id = line.objectID
        switch line.action {
        case .removed, .addedToInventory, .takenOutOfContainer, .takenFromVault, .takenFromKeyring:
            return move(id, to: .carried)
        case .worn:
            guard let slot = line.slot else { return false }
            if let displaced = worn?.slots[slot], displaced != id { forget(displaced) }
            return move(id, to: .worn(slot))
        case .putIntoContainer:
            guard let bag = line.container else { return false }
            return move(id, to: .inside(bag))
        case .leftInventory, .consumed, .putIntoVault, .putOnKeyring:
            guard locations[id] != nil || bags[id] != nil else { return false }
            forget(id)
            return true
        }
    }

    /// Move `id` to the end of `location`'s listing, starting a partial
    /// listing when there is none.
    private mutating func move(_ id: Int, to location: Location) -> Bool {
        var named = false
        if pending?.objectID == id, let pending {
            named = rows[id] != pending
            rows[id] = pending
            self.pending = nil
        }
        if let current = locations[id] {
            guard current != location else { return named }
            unlist(id, from: current)
        }
        locations[id] = location
        switch location {
        case .carried:
            var listing = carried ?? Listing()
            listing.objectIDs.append(id)
            carried = listing
        case .worn(let slot):
            var listing = worn ?? Worn()
            listing.slots[slot] = id
            worn = listing
        case .inside(let bag):
            var listing = bags[bag] ?? Listing()
            listing.objectIDs.append(id)
            bags[bag] = listing
        }
        return true
    }

    /// Take `id` out of the listing `location` names.
    private mutating func unlist(_ id: Int, from location: Location) {
        switch location {
        case .carried:
            carried?.objectIDs.removeAll { $0 == id }
        case .worn(let slot):
            if worn?.slots[slot] == id { worn?.slots[slot] = nil }
        case .inside(let bag):
            bags[bag]?.objectIDs.removeAll { $0 == id }
        }
    }

    /// `id` left your inventory: forget it and, if it's a bag, what it
    /// held. `unlisted`: its listing has already been replaced.
    private mutating func forget(_ id: Int, unlisted: Bool = false) {
        if !unlisted, let current = locations[id] { unlist(id, from: current) }
        locations[id] = nil
        rows[id] = nil
        if pending?.objectID == id { pending = nil }
        guard let contents = bags.removeValue(forKey: id) else { return }
        for inner in contents.objectIDs where locations[inner] == .inside(id) {
            forget(inner, unlisted: true)
        }
    }
}
