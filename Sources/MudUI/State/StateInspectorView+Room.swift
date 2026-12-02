import Foundation
import MudCore
import SwiftUI

/// The State inspector's Room and Exits sections (S0b item 3, #84): what the
/// model names from `GMCPState` and the Mapper, with each exit's sources, so
/// a disagreement between them shows.
struct StateInspectorRoomSections: View {
    let state: ActionableState

    var body: some View {
        let summary = StateInspectorRoom(state)
        Section("Room") {
            Text(summary.room).font(.body.monospaced())
        }
        Section {
            ForEach(summary.exits, id: \.self) { row in
                LabeledContent {
                    Text(row.detail)
                } label: {
                    Text(row.command).font(.body.monospaced())
                    Text(row.sources)
                }
            }
        } header: {
            Text("Exits")
        } footer: {
            Text(summary.exitsFooter)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The State inspector's Vitals and combat section (S0b item 3, #84), on
/// the Character tab.
struct StateInspectorVitalsSection: View {
    let state: ActionableState

    var body: some View {
        Section("Vitals and combat") {
            ForEach(StateInspectorRoom(state).vitals, id: \.self) { text in
                Text(text).font(.body.monospaced())
            }
        }
    }
}

/// Room, exits, vitals and combat as the inspector lists them. Pure, so it
/// is tested without a view.
public struct StateInspectorRoom: Sendable, Equatable {
    public struct ExitRow: Sendable, Hashable {
        /// `north`, `enter portal`.
        public let command: String
        /// "→ 31410 · open", "maze · closed", "mapped → 47100".
        public let detail: String
        /// "room.info, {exits}".
        public let sources: String
    }

    /// "31407 · The Entrance(?) to the Labyrinth · labyrinth", or why not.
    public let room: String
    public let exits: [ExitRow]
    /// What became of the `{exits}` lines, and what isn't known.
    public let exitsFooter: String
    /// "HP 1080/1297", …, "State 8: in combat", "Enemy a crossbill, 54%".
    public let vitals: [String]

    public init(_ state: ActionableState) {
        room = Self.roomText(state.room)
        exits = (state.exits?.exits ?? []).map(Self.row)
        exitsFooter = Self.footer(state)
        vitals = Self.vitalsLines(state.vitals) + Self.combatLines(state.combat)
    }

    private static func roomText(_ room: RoomInfo?) -> String {
        guard let room else { return "Not seen this connection" }
        let num = room.num == -1 ? "-1 (not mappable)" : "\(room.num)"
        return [num, room.name, room.zone].compactMap(\.self).joined(separator: " · ")
    }

    private static func row(_ exit: RoomExits.Exit) -> ExitRow {
        let destination = switch exit.destination {
        case .room(let num): "→ \(num)"
        case .maze: "maze"
        case .mapped(let uid): "mapped → \(uid)"
        case .unknown: "destination not given"
        }
        let door = switch exit.closed {
        case true?: " · closed"
        case false?: " · open"
        case nil: exit.isCustom ? "" : " · door not shown"
        }
        var sources: [String] = []
        if exit.listedBy.contains(.roomInfo) { sources.append("room.info") }
        if exit.listedBy.contains(.exitsLine) { sources.append("{exits}") }
        if exit.listedBy.contains(.mapper) { sources.append("mapper") }
        return ExitRow(
            command: exit.command,
            detail: destination + door,
            sources: sources.joined(separator: ", ")
        )
    }

    private static func footer(_ state: ActionableState) -> String {
        var parts: [String] = []
        if let exits = state.exits {
            if exits.hasUnmappedCustomExit {
                parts.append("The game shows a custom exit (other) that the mapper doesn't have.")
            }
            if !exits.mapperAnswered { parts.append("No mapper: custom exits unknown.") }
        } else if state.room?.num == -1 {
            parts.append("Unknown: this room isn't mappable, and its {exits} line hasn't arrived.")
        } else {
            parts.append("Unknown until room.info arrives.")
        }
        let counts = state.exitLines
        parts.append("{exits} lines: \(counts.applied) applied, \(counts.forAnotherRoom) for a room "
            + "already left, \(counts.unreadable) unreadable.")
        return parts.joined(separator: " ")
    }

    private static func vitalsLines(_ vitals: Vitals?) -> [String] {
        guard let vitals else { return ["Vitals not seen this connection"] }
        func line(_ name: String, _ value: Int, _ max: Int?) -> String {
            "\(name) \(value)" + (max.map { "/\($0)" } ?? "")
        }
        return [
            line("HP", vitals.current.hp, vitals.max?.maxhp),
            line("Mana", vitals.current.mana, vitals.max?.maxmana),
            line("Moves", vitals.current.moves, vitals.max?.maxmoves)
        ]
    }

    private static func combatLines(_ combat: Combat?) -> [String] {
        guard let combat else { return ["Status not seen this connection"] }
        var lines = [combat.state.map { "State \($0): \(Combat.stateName($0))" } ?? "State not given"]
        if let enemy = combat.enemy {
            lines.append("Enemy \(enemy)" + (combat.enemyPercent.map { ", \($0)%" } ?? ""))
        }
        return lines
    }
}
