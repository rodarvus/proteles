import Foundation
@testable import MudCore

/// Item 3's invariants for ``StateRecorder`` (S0b item 3, #84): room, exits
/// and combat, each checked against the raw JSON or line text read here a
/// second time, without the model's parsers.
extension StateRecorder {
    private static func object(_ json: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    }

    /// The model's room is the last `room.info`'s, and its exits are
    /// remembered here for the `{exits}` check.
    mutating func checkModelRoom(_ message: GMCPMessage, before: Int?) {
        guard message.package.lowercased() == "room.info",
              let object = Self.object(message.json) else { return }
        let num = (object["num"] as? NSNumber)?.intValue
        if num != before { roomPin.roomChanges += 1 }
        if tracker.state.room?.num != num {
            roomViolations.append("model room \(tracker.state.room?.num ?? -2) ≠ room.info \(num ?? -2)")
        }
        let exits = (object["exits"] as? [String: Any]).map { Set($0.keys.map { $0.lowercased() }) }
        roomExits = num == -1 ? nil : (exits ?? [])
    }

    /// The model is fighting exactly when the game names an enemy, which it
    /// does only in combat (state 8) or asleep mid-fight (state 9).
    mutating func checkCombat(_ message: GMCPMessage) {
        guard message.package.lowercased() == "char.status",
              let object = Self.object(message.json) else { return }
        let state = (object["state"] as? NSNumber)?.intValue
        let named = !((object["enemy"] as? String) ?? "").isEmpty
        if named { roomPin.fightingPackets += 1 }
        if named, state != 8, state != 9 {
            roomViolations.append("char.status state \(state ?? -1) names an enemy")
        }
        if state == 8, !named { roomViolations.append("char.status state 8 names no enemy") }
        if tracker.state.combat?.fighting != named {
            roomViolations.append("model fighting \(String(describing: tracker.state.combat?.fighting)) "
                + "≠ enemy named \(named)")
        }
    }

    /// An `{exits}` line, read by splitting on spaces: applied lines match the
    /// model; set-aside lines don't fit the room's `room.info`.
    mutating func checkExitsLine(_ text: String, before: ActionableState, index: Int) {
        let words = [
            "north",
            "east",
            "south",
            "west",
            "up",
            "down",
            "northeast",
            "northwest",
            "southeast",
            "southwest"
        ]
        let keys = ["n", "e", "s", "w", "u", "d", "ne", "nw", "se", "sw"]
        let body = text.replacingOccurrences(of: "{exits}[ Exits: ", with: "").replacingOccurrences(
            of: " ]",
            with: ""
        )
        var shown: [String: Bool] = [:]
        for token in body.split(separator: " ") where token != "other" && token != "none" {
            let closed = token.hasPrefix("(")
            let word = token.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            if let at = words.firstIndex(of: word) { shown[keys[at]] = closed }
        }
        let applied = tracker.state.exitLines.applied > before.exitLines.applied
        let setAside = tracker.state.exitLines.forAnotherRoom > before.exitLines.forAnotherRoom
        if applied {
            let model = tracker.state.exits?.exits.filter { !$0.isCustom } ?? []
            let modelShown = Dictionary(model.compactMap { exit in
                exit.closed
                    .flatMap { closed in words.firstIndex(of: exit.command).map { (keys[$0], closed) } }
            }) { first, _ in first }
            if modelShown != shown { roomViolations.append("\(index): applied \(text) as \(modelShown)") }
            if shown.values.contains(true) { roomPin.closedDoorLines += 1 }
            if let roomExits, Set(shown.keys) != roomExits {
                roomViolations.append("\(index): applied \(text) to a room with \(roomExits.sorted())")
            }
        } else if setAside, tracker.state.room != nil, roomExits == nil || Set(shown.keys) == roomExits {
            roomViolations.append("\(index): set aside \(text), which fits the room")
        }
    }
}
