import Foundation
import MudCore
import SwiftUI

/// The State inspector's Items section (S0b item 4, #84): carried, worn by
/// slot, the listed bags and the portals, each saying whether a full list
/// started it or only `{invmon}` has named it.
struct StateInspectorItemsSection: View {
    let items: Items

    var body: some View {
        let summary = StateInspectorItems(items)
        Section {
            ForEach(summary.rows, id: \.self) { row in
                LabeledContent {
                    Text(row.detail)
                } label: {
                    Text(row.name)
                    if let note = row.note { Text(note) }
                }
            }
        } header: {
            Text("Items")
        } footer: {
            Text("A full list (invdata, eqdata, invdata <bag>) replaces its listing; {invmon} "
                + "keeps it current. Partial: only what {invmon} has named. Proteles sends no list here.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Items as the inspector lists them. Pure, so it is tested without a view.
public struct StateInspectorItems: Sendable, Equatable {
    public struct Row: Sendable, Hashable {
        /// "Carried", "Worn", "Bag 3629436877", "Portal".
        public let name: String
        /// "23 items · listed at 18:49:36", "2 items · partial", an objectid.
        public let detail: String
        /// A bag's or portal's name, a slot's item.
        public let note: String?
    }

    public let rows: [Row]

    public init(_ items: Items, timeZone: TimeZone = .current) {
        let carried = items.carried
        let worn = items.worn
        var rows = [
            Self.listingRow("Carried", count: carried?.objectIDs.count, carried?.listedAt, in: timeZone),
            Self.listingRow("Worn", count: worn?.slots.count, worn?.listedAt, in: timeZone)
        ]
        for (slot, id) in (worn?.slots ?? [:]).sorted(by: { $0.key < $1.key }) {
            let name = "  " + (slot.name ?? "slot \(slot.rawValue)")
            rows.append(Row(name: name, detail: "\(id)", note: items.item(id)?.plainName ?? "not named yet"))
        }
        for bag in items.bags.keys.sorted() {
            let listing = items.bags[bag]
            let count = listing?.objectIDs.count
            let row = Self.listingRow("Bag \(bag)", count: count, listing?.listedAt, in: timeZone)
            rows.append(Row(name: row.name, detail: row.detail, note: items.item(bag)?.plainName))
        }
        for portal in items.portals {
            let place = switch portal.location {
            case .carried: "carried"
            case .worn: "in the portal slot"
            case .inside(let bag): "in bag \(bag)"
            }
            let detail = "\(portal.item.objectID) · \(place)"
            rows.append(Row(name: "Portal", detail: detail, note: portal.item.plainName))
        }
        self.rows = rows
    }

    /// `count` is `nil` when the listing is unknown.
    private static func listingRow(
        _ name: String,
        count: Int?,
        _ listedAt: Date?,
        in timeZone: TimeZone
    ) -> Row {
        guard let count else { return Row(name: name, detail: "Not seen this connection", note: nil) }
        let noun = count == 1 ? "item" : "items"
        guard let listedAt else { return Row(name: name, detail: "\(count) \(noun) · partial", note: nil) }
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = timeZone
        let detail = "\(count) \(noun) · listed at \(listedAt.formatted(style))"
        return Row(name: name, detail: detail, note: nil)
    }
}
