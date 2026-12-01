import Foundation

/// One of your items, as a row of `{invdata}`, `{eqdata}` or `{invitem}`
/// describes it (S0b item 4, #84; `docs/plans/S0B_ITEM4_PROPOSAL.md`). Its
/// handle is the ``objectID``, which every command that takes an item
/// accepts.
public struct Item: Sendable, Equatable {
    public let objectID: Int
    /// The flag letters as sent (`NKMGH`); read them with ``has(_:)``.
    public let flags: String
    /// The name as sent, with its `@` colour codes and any trailing space.
    public let name: String
    public let level: Int
    public let type: ItemType
    public let isUnique: Bool
    /// The slot it's worn in, by the row; `nil` (sent as -1) when not worn.
    public let wearSlot: WearSlot?
    /// Seconds left on a timed item (a key lasting 14 days is 1,209,600);
    /// `nil` (sent as -1) for most items.
    public let timer: Int?

    public init(
        objectID: Int,
        flags: String,
        name: String,
        level: Int,
        type: ItemType,
        isUnique: Bool,
        wearSlot: WearSlot?,
        timer: Int?
    ) {
        self.objectID = objectID
        self.flags = flags
        self.name = name
        self.level = level
        self.type = type
        self.isUnique = isUnique
        self.wearSlot = wearSlot
        self.timer = timer
    }

    /// The name without colour codes.
    public var plainName: String {
        AardwolfColor.stripped(name)
    }

    /// Whether the row carries `flag`.
    public func has(_ flag: Flag) -> Bool {
        flags.contains(flag.rawValue)
    }

    /// The flag letters `help invdata` documents (`docs/AARDWOLF_DATA_FEEDS.md`).
    public enum Flag: Character, CaseIterable, Sendable {
        case nolocate = "N", invisible = "I", kept = "K", glowing = "G", magical = "M"
        case cursed = "C", humming = "H"
        /// Temporary.
        case envenomed = "E", tempered = "T", weakened = "W"
    }
}

/// An item's `type` field: the number as sent, and its name from
/// `help invdata` when it has one. 23 has none: `help invdata` skips it,
/// dinv calls it "unused", yet it's the commonest `{invitem}` type
/// (feathers, tip pouches).
public struct ItemType: RawRepresentable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let container = ItemType(rawValue: 11)
    public static let portal = ItemType(rawValue: 20)

    public var name: String? {
        let index = rawValue - 1
        guard Self.names.indices.contains(index), !Self.names[index].isEmpty else { return nil }
        return Self.names[index]
    }

    private static let names = [
        "Light", "Scroll", "Wand", "Stave", "Weapon", "Treasure", "Armor", "Potion", "Furniture",
        "Trash", "Container", "Drink Container", "Key", "Food", "Boat", "Mob Corpse", "Player Corpse",
        "Fountain", "Pill", "Portal", "Beacon", "Gift Card", "", "Raw Material", "Campfire", "Forge",
        "Runestone"
    ]
}

/// A wear slot: the number Aardwolf sends, and dinv's name for it
/// (`dinv_data.lua`). 31 is the portal slot.
public struct WearSlot: RawRepresentable, Hashable, Comparable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let portal = WearSlot(rawValue: 31)

    public static func < (lhs: WearSlot, rhs: WearSlot) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var name: String? {
        Self.names[rawValue]
    }

    private static let names = [
        0: "light", 1: "head", 2: "eyes", 3: "lear", 4: "rear", 5: "neck1", 6: "neck2", 7: "back",
        8: "medal1", 9: "medal2", 10: "medal3", 11: "medal4", 12: "torso", 13: "body", 14: "waist",
        15: "arms", 16: "lwrist", 17: "rwrist", 18: "hands", 19: "lfinger", 20: "rfinger", 21: "legs",
        22: "feet", 23: "shield", 24: "wielded", 25: "second", 26: "hold", 27: "float", 30: "above",
        31: "portal", 32: "sleeping", 33: "ready"
    ]
}

/// One `{invmon}` line: `{invmon}6,3795471599,3629436877,-1` — an action,
/// the item, the container and the wear slot. It names no item; an
/// `{invitem}` row precedes every item added to your inventory.
public struct InvmonLine: Sendable, Equatable {
    /// The actions, as dinv names them (`dinv_dbot.lua`).
    public enum Action: Int, Sendable {
        /// Taken off a slot, into your inventory.
        case removed = 1
        case worn = 2
        /// Dropped, given, sold: out of your inventory.
        case leftInventory = 3
        case addedToInventory = 4
        case takenOutOfContainer = 5
        case putIntoContainer = 6
        case consumed = 7
        /// No recorded instances: handled as dinv does (structural only).
        case putIntoVault = 9
        case takenFromVault = 10
        case putOnKeyring = 11
        case takenFromKeyring = 12
    }

    public let action: Action
    public let objectID: Int
    /// The bag, for ``Action/takenOutOfContainer`` and
    /// ``Action/putIntoContainer``; `nil` (sent as -1) otherwise.
    public let container: Int?
    /// The slot, for ``Action/removed`` and ``Action/worn``; `nil` otherwise.
    public let slot: WearSlot?

    /// The line, or `nil` when it isn't a readable `{invmon}`.
    public static func parse(_ text: String) -> InvmonLine? {
        let utf8 = text.utf8
        guard let close = utf8.firstIndex(of: UInt8(ascii: "}")) else { return nil }
        let fields = utf8[utf8.index(after: close)...].split(
            separator: UInt8(ascii: ","),
            omittingEmptySubsequences: false
        )
        guard fields.count == 4,
              let raw = ItemRow.unsigned(fields[0]), let action = Action(rawValue: raw),
              let objectID = ItemRow.unsigned(fields[1]),
              let container = ItemRow.signed(fields[2]),
              let slot = ItemRow.signed(fields[3])
        else { return nil }
        return InvmonLine(
            action: action,
            objectID: objectID,
            container: container < 0 ? nil : container,
            slot: slot < 0 ? nil : WearSlot(rawValue: slot)
        )
    }
}
