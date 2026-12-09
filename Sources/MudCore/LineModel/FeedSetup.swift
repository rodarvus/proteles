import Foundation

/// The server-side settings Proteles reads, checked once per connection and
/// offered once per character (#87; `docs/plans/TAG_SETUP_PROPOSAL.md`, D-130,
/// D-131, D-133). Pure: the session sends and gags, this decides.
///
/// D-123 still holds: `CHANNELS`, `TELLS` and `SAYS` are never in this list.
public enum FeedSetting: String, CaseIterable, Sendable, Codable {
    case globalTags
    case exits
    case roomchars
    case roomobjs
    case spellups
    case skillgains
    case invmon

    /// The name the player sees in the offer and in `feeds`.
    public var displayName: String {
        switch self {
        case .globalTags: "Tags (all families)"
        case .exits: "EXITS tags"
        case .roomchars: "ROOMCHARS tags"
        case .roomobjs: "ROOMOBJS tags"
        case .spellups: "SPELLUPS tags"
        case .skillgains: "SKILLGAINS tags"
        case .invmon: "invmon"
        }
    }

    /// What it's for, in one line.
    public var purpose: String {
        switch self {
        case .globalTags: "the switch every family below depends on"
        case .exits: "closed doors, and exits in rooms the map can't place"
        case .roomchars: "who is in the room, for Consider"
        case .roomobjs: "the items on the floor"
        case .spellups: "your spells, affects and recoveries, and their sounds"
        case .skillgains: "your spellbook staying current"
        case .invmon: "your carried, worn and bagged items staying current"
        }
    }

    /// The command that turns it on. `invmon` is a toggle, so the session
    /// only ever sends it when the game has said it's off.
    public var enableCommand: String {
        switch self {
        case .globalTags: "tags on"
        case .invmon: "invmon"
        default: "tags \(rawValue) on"
        }
    }

    /// Its row name in the bare `tags` command's table, for the families.
    var tableName: String? {
        switch self {
        case .globalTags, .invmon: nil
        default: rawValue.uppercased()
        }
    }
}

/// What one check found: each family's row from the `tags` table, the table's
/// global line, and `invmon` from GMCP `config`. `nil` is "not told".
public struct FeedSettingsReport: Sendable, Equatable {
    public var families: [String: Bool] = [:]
    public var globalTagsOn: Bool?
    public var invmon: Bool?

    public init(families: [String: Bool] = [:], globalTagsOn: Bool? = nil, invmon: Bool? = nil) {
        self.families = families
        self.globalTagsOn = globalTagsOn
        self.invmon = invmon
    }

    /// Whether `setting` is on, or nil if this check wasn't told.
    public func isOn(_ setting: FeedSetting) -> Bool? {
        switch setting {
        case .globalTags: globalTagsOn
        case .invmon: invmon
        default: setting.tableName.flatMap { families[$0] }
        }
    }

    /// The settings known to be off, in `FeedSetting` order. Unknown ones are
    /// never reported missing: silence is not "off".
    public var missing: [FeedSetting] {
        FeedSetting.allCases.filter { isOn($0) == false }
    }
}

/// Reads the bare `tags` command's reply while a check is open, deciding per
/// line what to hide. The reply is one fixed table (recorded in
/// `session-20260907-070552`): a `Tag Name … Status` header, a dashed rule, a
/// `NAME  description  YES|NO` row per family, and `Global tags option (tags
/// on/off) is On.` Other output can arrive before it, so anything that isn't
/// the table's shape passes through.
public struct TagsTableReader: Sendable, Equatable {
    public enum Verdict: Sendable, Equatable {
        /// Not part of the table: show it.
        case pass
        /// Part of the table: hide it.
        case gag
        /// The table's last line: hide it; the report is complete.
        case finished
    }

    public private(set) var report = FeedSettingsReport()
    public private(set) var sawHeader = false
    public private(set) var isFinished = false

    public init() {}

    public mutating func consume(_ text: String) -> Verdict {
        guard !isFinished else { return .pass }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !sawHeader {
            guard Self.isHeader(trimmed) else { return .pass }
            sawHeader = true
            return .gag
        }
        if Self.isRule(trimmed) { return .gag }
        if let globalOn = Self.globalLine(trimmed) {
            report.globalTagsOn = globalOn
            isFinished = true
            return .finished
        }
        if let (name, isOn) = Self.row(trimmed) {
            report.families[name] = isOn
            return .gag
        }
        return .pass
    }

    /// The header can arrive glued to the end of a prompt line (the game's
    /// `config` table does: `[…]> Command  Description  Status`), so it's
    /// found anywhere in the line. Hiding that line hides a redundant prompt.
    static func isHeader(_ text: String) -> Bool {
        guard let start = text.range(of: "Tag Name ") else { return false }
        let rest = text[start.upperBound...]
        return rest.contains("Description") && rest.hasSuffix("Status")
    }

    /// `------------  -----…-----  ------`
    static func isRule(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0 == "-" || $0 == " " } && text.contains(" ")
    }

    /// `Global tags option (tags on/off) is On.` → true; any other word → false.
    static func globalLine(_ text: String) -> Bool? {
        let prefix = "Global tags option (tags on/off) is "
        guard text.hasPrefix(prefix), text.hasSuffix(".") else { return nil }
        let word = text.dropFirst(prefix.count).dropLast()
        return word.lowercased() == "on"
    }

    /// `ROOMOBJS      Display tags around items in a room.     YES`
    static func row(_ text: String) -> (String, Bool)? {
        let isOn: Bool
        if text.hasSuffix(" YES") {
            isOn = true
        } else if text.hasSuffix(" NO") {
            isOn = false
        } else {
            return nil
        }
        let name = text.prefix { $0 != " " }
        guard !name.isEmpty,
              name.allSatisfy({ ("A"..."Z").contains($0) || ("0"..."9").contains($0) }),
              text.dropFirst(name.count).hasPrefix("  ")
        else { return nil }
        return (String(name), isOn)
    }
}

/// Lines the game sends back when this flow turns something on: `Tag option
/// roomobjs turned ON` (S&D gags the same shape) and `invmon`'s "You will now
/// see inventory update tags." Hidden only while an enable is in flight.
public enum FeedSetupConfirmation {
    public static func matches(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == "You will now see inventory update tags." { return true }
        return trimmed.hasPrefix("Tag option ") && trimmed.hasSuffix(" turned ON")
    }
}

/// Hides the tag blocks of the baselines this flow asks for at login
/// (`eqdata`, `slist`: D-133), from each block's opening marker to its close.
/// The state model reads them before any gag, so hiding loses nothing. Lines
/// outside an expected block pass through.
public struct SolicitedBlocks: Sendable, Equatable {
    /// Blocks still expected, by tag name (`eqdata`, `spellheaders`,
    /// `recoveries`).
    public private(set) var expected: Set<String>
    private var open: String?

    public init(expected: Set<String>) {
        self.expected = expected
    }

    /// Every expected block has closed.
    public var isFinished: Bool {
        expected.isEmpty && open == nil
    }

    /// Whether to hide `text`.
    public mutating func consume(_ text: String) -> Bool {
        if let name = open {
            if text.hasPrefix("{/\(name)}") {
                open = nil
                expected.remove(name)
            }
            return true
        }
        for name in expected where text.hasPrefix("{\(name)}") {
            open = name
            return true
        }
        return false
    }
}
