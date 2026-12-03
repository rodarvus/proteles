import Foundation
import MudCore
import SwiftUI

/// The State inspector's Quest and Campaign or GQ sections (S0b item 6, #84):
/// the quest from `comm.quest`, and the list Search-and-Destroy last
/// published, with each target's index and keyword.
struct StateInspectorTargetsSections: View {
    let targets: Targets

    var body: some View {
        let summary = StateInspectorTargets(targets)
        section("Quest", summary.quest, footer: Self.questFooter)
        section("Campaign or GQ", summary.list, footer: Self.listFooter)
    }

    private static let questFooter = "From comm.quest GMCP: known with or without Search-and-Destroy. "
        + "Times are to the minute."
    private static let listFooter = "Campaigns and GQs reach the client only as prose, which "
        + "Search-and-Destroy parses: this is its list as it last published it. Proteles sends nothing here."

    private func section(_ title: String, _ rows: [StateInspectorTargets.Row], footer: String) -> some View {
        Section {
            ForEach(rows, id: \.self) { row in
                LabeledContent {
                    Text(row.detail)
                } label: {
                    Text(row.name)
                    if let note = row.note { Text(note) }
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Targets as the inspector lists them. Pure, so it is tested without a view.
public struct StateInspectorTargets: Sendable, Equatable {
    public struct Row: Sendable, Hashable {
        /// "Status", "Target", "Ends", "List", "3. a dog".
        public let name: String
        /// "Hunting", "a jotun", "at 18:52", "Campaign · 7 targets", "'dog'".
        public let detail: String
        /// "Thrivaldi's Cave · Jotunheim", "War of the Wizards · dead".
        public let note: String?
    }

    public let quest: [Row]
    public let list: [Row]

    public init(_ targets: Targets, timeZone: TimeZone = .current) {
        quest = Self.questRows(targets.quest, in: timeZone)
        list = Self.listRows(targets.list, in: timeZone)
    }

    private static func questRows(_ quest: QuestState?, in timeZone: TimeZone) -> [Row] {
        guard let quest else { return [Row(name: "Status", detail: "Not seen this connection", note: nil)] }
        let status = switch quest.phase {
        case .hunting: "Hunting"
        case .missing: "Target missing from its room and area"
        case .killed: "Killed: return to the questmaster"
        case .waiting: quest.availableAt.map { "Waiting until \(time($0, in: timeZone))" } ?? "Waiting"
        case .ready: "Ready for a quest"
        }
        var rows = [Row(name: "Status", detail: status, note: "since \(time(quest.updatedAt, in: timeZone))")]
        if let target = quest.target {
            let place = [target.room, target.area].filter { !$0.isEmpty }.joined(separator: " · ")
            rows.append(Row(name: "Target", detail: target.mob, note: place.isEmpty ? nil : place))
        }
        if let ends = quest.endsAt, quest.isOnQuest {
            rows.append(Row(name: "Ends", detail: "at \(time(ends, in: timeZone))", note: nil))
        }
        return rows
    }

    private static func listRows(_ list: TargetList?, in timeZone: TimeZone) -> [Row] {
        guard let list else {
            return [Row(
                name: "List",
                detail: "Not published this connection",
                note: "needs Search-and-Destroy"
            )]
        }
        let activity = switch list.activity {
        case .campaign: "Campaign"
        case .globalQuest: "Global quest"
        case .none: "Neither"
        }
        let count = list.targets.count
        var on: [String] = []
        if list.onCampaign { on.append("campaign") }
        if list.onGlobalQuest { on.append("GQ") }
        var rows = [Row(
            name: "List",
            detail: "\(activity) · \(count) \(count == 1 ? "target" : "targets")",
            note: "on: \(on.isEmpty ? "neither" : on.joined(separator: " and ")) · published at "
                + time(list.publishedAt, in: timeZone)
        )]
        for target in list.targets {
            var flags: [String] = []
            if target.current { flags.append("hunting") }
            if target.dead { flags.append("dead") }
            if target.unlikely { flags.append("unlikely") }
            let place = [target.room ?? target.location, target.area].compactMap(\.self)
                .filter { !$0.isEmpty }
            rows.append(Row(
                name: "\(target.index). \(target.mob ?? "unnamed")",
                detail: target.keyword.map { "'\($0)'" } ?? "no keyword",
                note: (place + flags).isEmpty ? nil : (place + flags).joined(separator: " · ")
            ))
        }
        return rows
    }

    private static func time(_ date: Date, in timeZone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
