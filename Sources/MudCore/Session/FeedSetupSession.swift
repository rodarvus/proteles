import Foundation

/// The one-time offer for a character (#87): what's off, for the app's dialog.
/// `missing` may be empty: the offer then asks only to keep worn items and the
/// spellbook current at login (D-133).
public struct FeedOffer: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let character: String
    public let missing: [FeedSetting]

    public init(id: UUID = UUID(), character: String, missing: [FeedSetting]) {
        self.id = id
        self.character = character
        self.missing = missing
    }
}

/// What the app hears from the feed setup.
public enum FeedSetupEvent: Sendable, Equatable {
    /// Show the one-time dialog.
    case offer(FeedOffer)
    /// The player accepted: turn on "Clean Aardwolf tag markers", or the
    /// families just turned on would show their raw `{…}` markers.
    case enableCleanMarkers
}

/// The player's answer to the dialog.
public enum FeedOfferChoice: Sendable, Equatable {
    /// Turn the missing settings on, and keep worn items and the spellbook
    /// current at each login.
    case turnOn
    /// Print the commands, for typing in-game.
    case showCommands
    case notNow
}

/// The per-connection state of #87's feed check, held by the session. Every
/// window is opened by something this flow sent, and closes on its reply or
/// after ``FeedSetupSession/window``, so a line is only ever hidden in reply.
struct FeedSetupSession {
    /// How long a reply may take before the flow stops waiting and hides
    /// nothing more.
    static let window: TimeInterval = 20

    enum Reason: Equatable {
        /// The login check: offer once, then warn in one line.
        case login
        /// `feeds`: print the status.
        case status
        /// `feeds on`: turn on what's off.
        case enable
        /// After turning things on: say whether they took.
        case recheck
    }

    struct Check {
        let reason: Reason
        let character: String
        let openedAt: Date
        var reader = TagsTableReader()
    }

    /// The login check has been scheduled on this connection.
    var loginCheckScheduled = false
    /// The baselines (`eqdata`, `slist`) have been asked for on this
    /// connection.
    var baselinesSent = false
    /// `invmon` as GMCP `config` last reported it.
    var invmon: Bool?

    var check: Check?
    var confirmationsUntil: Date?
    var baseline: SolicitedBlocks?
    var baselineOpenedAt: Date?

    /// Whether any window is open. The per-line cost when none is: this.
    var isListening: Bool {
        check != nil || confirmationsUntil != nil || baseline != nil
    }

    /// `invmon` from a GMCP `config` packet, e.g. `{ "invmon" : "YES" }`.
    static func invmon(fromConfig json: String) -> Bool? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = object["invmon"] as? String
        else { return nil }
        switch value.uppercased() {
        case "YES": return true
        case "NO": return false
        default: return nil
        }
    }
}

/// The `feeds` console command (#87): `feeds`, `feeds on`, `feeds off`.
enum FeedsCommand: Equatable {
    case status
    case on
    case off
    case usage

    static func parse(_ command: String) -> FeedsCommand? {
        let words = command.split(separator: " ").map { $0.lowercased() }
        guard words.first == "feeds" else { return nil }
        switch words.dropFirst().first {
        case nil: return .status
        case "on": return words.count == 2 ? .on : .usage
        case "off": return words.count == 2 ? .off : .usage
        default: return .usage
        }
    }
}
