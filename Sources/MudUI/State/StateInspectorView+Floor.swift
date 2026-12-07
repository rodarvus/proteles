import Foundation
import MudCore
import SwiftUI

/// The State inspector's Floor section (S0b item 7, #84): each `{roomobjs}`
/// line with its count and flags, the keyword it resolves to and where that
/// came from, the other candidates, and whether the keyword is shared with
/// another line.
struct StateInspectorFloorSection: View {
    let floor: FloorItems?

    var body: some View {
        let summary = StateInspectorFloor(floor)
        Section {
            LabeledContent("List", value: summary.status)
            ForEach(summary.rows, id: \.self) { row in
                LabeledContent {
                    Text(row.keyword).font(.body.monospaced())
                } label: {
                    Text(row.description)
                    Text(row.detail)
                }
            }
        } header: {
            Text("Floor")
        } footer: {
            Text(StateInspectorFloor.footer)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The floor as the inspector lists it. Pure, so it is tested without a
/// view.
public struct StateInspectorFloor: Sendable, Equatable {
    /// One floor line.
    public struct Row: Sendable, Hashable {
        /// `( 2) (M)(G) A bough of the great forest heart lies here.`
        public let description: String
        /// `'bough'`, or `none` when nothing could be a keyword.
        public let keyword: String
        /// "guessed · also: heart, forest · shared with another line".
        public let detail: String
    }

    /// "Not known: …", "Empty, room 12721 at 18:49:36", "3 items, …".
    public let status: String
    public let rows: [Row]

    public init(_ floor: FloorItems?, timeZone: TimeZone = .current) {
        guard let floor else {
            status = "Not known: no {roomobjs} this connection."
            rows = []
            return
        }
        let room = floor.room.map { "room \($0)" } ?? "room unknown"
        let lines = floor.items.count == 1 ? "line" : "lines"
        let size = floor.items.isEmpty ? "Empty" : "\(floor.items.count) \(lines)"
        status = "\(size), \(room) at \(Self.time(floor.since, timeZone))"
        rows = floor.items.map(Self.row)
    }

    public static let footer = "Floor items are {roomobjs}: room descriptions, never names, so a keyword is "
        + "guessed from the description (best candidate first) unless you've named the item, and a corpse "
        + "is always `corpse`. “Shared” means another line could answer to the same keyword."

    private static func row(_ item: FloorItem) -> Row {
        let count = item.count > 1 ? "(\(item.count)) " : ""
        let flags = item.flags.map { "(\($0.rawValue))" }.joined()
        var detail = [item.keyword.map { text($0.source) } ?? "no candidates"]
        let others = item.candidates.filter { $0 != item.keyword?.keyword }
        if !others.isEmpty { detail.append("also: " + others.prefix(5).joined(separator: ", ")) }
        if item.isAmbiguous { detail.append("shared with another line") }
        return Row(
            description: (count + flags + " " + item.description).trimmingCharacters(in: .whitespaces),
            keyword: item.keyword.map { "'\($0.keyword)'" } ?? "none",
            detail: detail.joined(separator: " · ")
        )
    }

    private static func text(_ source: FloorKeywordBook.Source) -> String {
        switch source {
        case .player: "named by you"
        case .corpse: "corpse"
        case .guess: "guessed"
        }
    }

    private static func time(_ date: Date, _ timeZone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
