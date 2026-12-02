import Foundation
import MudCore
import SwiftUI

/// The State inspector's Spells section (S0b item 5, #84): the book, the
/// affects on you and the recoveries running, each with when it ends, and
/// the latest failures.
struct StateInspectorSpellsSection: View {
    let spells: Spells

    var body: some View {
        let summary = StateInspectorSpells(spells)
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
            Text("Spells")
        } footer: {
            Text("slist replaces the book and affects ({spellheaders}) and the recoveries ({recoveries}); "
                + "the spellup tags keep them current. Partial: only what the tags have named. "
                + "Proteles sends no slist here.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Spells as the inspector lists them. Pure, so it is tested without a view.
public struct StateInspectorSpells: Sendable, Equatable {
    public struct Row: Sendable, Hashable {
        /// "Book", "Affects", "  sanctuary", "Failed: acid blast".
        public let name: String
        /// "619 skills and spells · 212 learned · listed at 18:49:36",
        /// "until 18:52:10", "not_enough_mana at 18:50:02".
        public let detail: String
        public let note: String?
    }

    /// The most recent failures shown.
    static let failuresShown = 5

    public let rows: [Row]

    public init(_ spells: Spells, timeZone: TimeZone = .current) {
        var rows = [Self.bookRow(spells.book, in: timeZone)]
        rows.append(Self.timersRow("Affects", spells.affects, noun: "affect", in: timeZone))
        for (number, end) in (spells.affects?.endsAt ?? [:]).sorted(by: Self.byEnd) {
            let name = spells.spell(number)?.name ?? "spell \(number)"
            rows.append(Row(name: "  \(name)", detail: "until \(Self.time(end, in: timeZone))", note: nil))
        }
        rows.append(Self.timersRow("Recoveries running", spells.recoveries, noun: "recovery", in: timeZone))
        for (number, end) in (spells.recoveries?.endsAt ?? [:]).sorted(by: Self.byEnd) {
            let name = spells.recoveryNames[number] ?? "recovery \(number)"
            rows.append(Row(name: "  \(name)", detail: "until \(Self.time(end, in: timeZone))", note: nil))
        }
        let failures = spells.failures.sorted { $0.value.at > $1.value.at }.prefix(Self.failuresShown)
        for (number, failure) in failures {
            let reason = failure.reason.name ?? "reason \(failure.reason.rawValue)"
            rows.append(Row(
                name: "Failed: \(spells.spell(number)?.name ?? "spell \(number)")",
                detail: "\(reason) at \(Self.time(failure.at, in: timeZone))",
                note: failure.atOther ? "cast at another" : nil
            ))
        }
        self.rows = rows
    }

    private static func byEnd(_ lhs: (key: Int, value: Date), _ rhs: (key: Int, value: Date)) -> Bool {
        (lhs.value, lhs.key) < (rhs.value, rhs.key)
    }

    private static func bookRow(_ book: Spells.Book?, in timeZone: TimeZone) -> Row {
        guard let book else { return Row(name: "Book", detail: "Not seen this connection", note: nil) }
        let learned = book.spells.values.count(where: \.isLearned)
        let listed = "listed at \(time(book.listedAt, in: timeZone))"
        let detail = switch book.coverage {
        case .full: "\(book.spells.count) skills and spells · \(learned) learned · \(listed)"
        case .learned: "\(learned) learned · learned only · \(listed)"
        }
        return Row(name: "Book", detail: detail, note: nil)
    }

    private static func timersRow(
        _ name: String,
        _ timers: Spells.Timers?,
        noun: String,
        in timeZone: TimeZone
    ) -> Row {
        guard let timers else { return Row(name: name, detail: "Not seen this connection", note: nil) }
        let count = timers.endsAt.count
        let counted = "\(count) \(count == 1 ? noun : noun == "recovery" ? "recoveries" : noun + "s")"
        guard let listedAt = timers.listedAt else {
            return Row(name: name, detail: "\(counted) · partial", note: nil)
        }
        return Row(name: name, detail: "\(counted) · listed at \(time(listedAt, in: timeZone))", note: nil)
    }

    private static func time(_ date: Date, in timeZone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.timeZone = timeZone
        return date.formatted(style)
    }
}
