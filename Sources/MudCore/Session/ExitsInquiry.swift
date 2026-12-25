import Foundation

/// A custom exit the game names in its answer to `exits`.
public struct NamedCustomExit: Sendable, Equatable, Identifiable {
    /// The command that takes it, as the game names it: `bucket`.
    public let command: String
    /// The room it leads to, as the game names it.
    public let destination: String

    public var id: String {
        command
    }
}

/// Reads the custom exits out of one answer to `exits` (D-147), which names
/// what the `{exits}` line only calls `other`:
///
///     Obvious exits from [ North of the Grand Plaza ]:
///      North          : Whitewind Avenue
///      Custom         : Tinkers' Guild: Second Floor
///                       Name:  Bucket
///
/// The question is followed by an `echo` of ``endSentinel``, so the answer has
/// an end even where the game has no exits to show (in the dark, asleep).
struct ExitsInquiry: Sendable {
    static let endSentinel = "{ exits }"

    enum Disposition: Equatable {
        /// Not part of the answer.
        case pass
        /// Part of the answer: hide it.
        case hide
        /// The end of the answer: hide it, and ``exits`` is complete.
        case finished
    }

    private(set) var exits: [NamedCustomExit] = []
    private var isInTable = false
    /// The destination of a `Custom` row whose `Name:` is still to come.
    private var destination: String?

    mutating func consume(_ text: String) -> Disposition {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == Self.endSentinel { return .finished }
        if trimmed.hasPrefix("Obvious exits from ["), trimmed.hasSuffix("]:") {
            isInTable = true
            return .hide
        }
        guard isInTable else { return .pass }
        if let destination, trimmed.hasPrefix("Name:") {
            let name = trimmed.dropFirst("Name:".count).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                exits.append(NamedCustomExit(command: Self.command(name), destination: destination))
            }
            self.destination = nil
            return .hide
        }
        guard let row = Self.row(text) else {
            isInTable = false
            return .pass
        }
        destination = row.label == "Custom" ? row.value : nil
        return .hide
    }

    /// The game capitalises a name's first letter (`Bucket`); players type,
    /// and the Mapper holds, `bucket`.
    private static func command(_ name: String) -> String {
        name.prefix(1).lowercased() + name.dropFirst()
    }

    /// A table row: ` North          : Whitewind Avenue`, a closed door as
    /// `(Down)          : The door is closed.`.
    private static func row(_ text: String) -> (label: String, value: String)? {
        guard let colon = text.range(of: " : ") else { return nil }
        let label = text[..<colon.lowerBound].trimmingCharacters(in: .whitespaces)
        guard labels.contains(label.trimmingCharacters(in: ["(", ")"])) else { return nil }
        return (label, text[colon.upperBound...].trimmingCharacters(in: .whitespaces))
    }

    private static let labels: Set<String> = ["North", "East", "South", "West", "Up", "Down", "Custom"]
}
