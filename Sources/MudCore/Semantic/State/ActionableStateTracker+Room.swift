import Foundation

/// Room, exits, vitals and combat (S0b item 3, #84;
/// `docs/plans/S0B_ITEM3_PROPOSAL.md`): the owners' values taken in at the
/// GMCP seam, and the room's `{exits}` line.
extension ActionableStateTracker {
    /// Take the owners' values for one packet and report which named views
    /// changed. Vitals and combat alone don't publish to the UI at once
    /// (``liveRefresh``); everything else does.
    mutating func ingestOwned(package: String, json: String, owned: OwnedState?) -> Change {
        let isRoomInfo = package == "room.info"
        let before = (room: state.room, vitals: state.vitals, combat: state.combat)
        let exitsBefore = isRoomInfo ? state.exits : nil
        if let owned {
            state.gmcp = owned.gmcp
        } else {
            state.gmcp.apply(GMCPMessage(package: package, json: json))
        }
        var change = Change()
        if isRoomInfo {
            let num = state.room?.num
            if let num, state.exitsLine?.room != num { state.exitsLine = nil }
            state.mapperExits = num
                .flatMap { num in owned?.customExits.map { MapperExits(room: num, exits: $0) } }
            change.merge(ingest(room: num, area: state.room?.zone))
            if state.exits != exitsBefore { change.entities.insert(.exits) }
        }
        if state.room != before.room { change.entities.insert(.room) }
        if state.vitals != before.vitals { change.entities.insert(.vitals) }
        if state.combat != before.combat { change.entities.insert(.combat) }
        change.state = change.state || !change.entities.isSubset(of: Self.liveEntities)
        return change
    }

    /// One `{exits}` line: taken for the current room when its directions
    /// fit the room's `room.info` (``ExitsLine/fits(_:)``), else counted as
    /// a room already left. The counts publish as arrival counts do.
    mutating func ingestExitsLine(_ text: String) -> Change {
        countsPending = true
        guard let line = ExitsLine.parse(text) else {
            state.exitLines.unreadable += 1
            return .none
        }
        guard let room = state.room, line.fits(room) else {
            state.exitLines.forAnotherRoom += 1
            return .none
        }
        state.exitLines.applied += 1
        // The exits view changes exactly when the room's line does: the room,
        // its `room.info` and the Mapper's exits are as they were.
        let bound = BoundExitsLine(room: room.num, line: line)
        guard bound != state.exitsLine else { return .none }
        state.exitsLine = bound
        return Change(state: true, entities: [.exits])
    }
}
