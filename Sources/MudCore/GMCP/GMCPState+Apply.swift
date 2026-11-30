import Foundation

public extension GMCPState {
    /// Decode one character, room or group module into its slot. Returns
    /// whether it updated the state: a recognised package that decoded
    /// cleanly. A failed decode leaves the prior value intact, so a malformed
    /// payload never blanks anything.
    ///
    /// Pure, so the store, the corpus replay and tests share one decoder
    /// (S0b item 3). Aardwolf sends package names lowercased on the wire
    /// (`char.vitals`, `char.maxstats`, …); they match case-insensitively.
    /// `comm.tick` is the TickTimer plugin's (`GMCPStateStore.setLastTick`).
    @discardableResult
    mutating func apply(_ message: GMCPMessage) -> Bool {
        switch message.package.lowercased() {
        case "char.vitals": set(\.vitals, from: message, as: CharVitals.self)
        case "char.maxstats": set(\.maxStats, from: message, as: CharMaxStats.self)
        case "char.stats": set(\.stats, from: message, as: CharStats.self)
        case "char.status": set(\.status, from: message, as: CharStatus.self)
        case "char.worth": set(\.worth, from: message, as: CharWorth.self)
        case "char.base": set(\.base, from: message, as: CharBase.self)
        case "room.info": set(\.room, from: message, as: RoomInfo.self)
        case "group": setGroup(from: message)
        default: false
        }
    }

    /// Decode the `group` module; on a decode that shows you grouped, drop any
    /// pending invite from the new leader — accepting an invite produces no
    /// explicit "invitation accepted" line, only the `group` GMCP, so this is
    /// how an accepted invite leaves the pending list.
    private mutating func setGroup(from message: GMCPMessage) -> Bool {
        guard let value = try? message.decode(GroupInfo.self) else { return false }
        group = value
        if value.isGrouped, let leader = value.leader, !leader.isEmpty {
            pendingInvites.removeAll { $0.inviter.caseInsensitiveCompare(leader) == .orderedSame }
        }
        return true
    }

    private mutating func set<T: Decodable>(
        _ keyPath: WritableKeyPath<GMCPState, T?>,
        from message: GMCPMessage,
        as type: T.Type
    ) -> Bool {
        guard let value = try? message.decode(type) else { return false }
        self[keyPath: keyPath] = value
        return true
    }
}
