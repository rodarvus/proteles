import MudCore
import MudUI

/// Assembles the command line's completion vocabulary from the live session:
/// GMCP nouns (group member names, room-name words) as context, recent output
/// words, the verb set (the bundled Aardwolf commands, the user's alias verbs
/// and installed plugins' command words), the channel classification for
/// kind-aware ghosting (#31), and per-verb argument sources (#32).
///
/// Moved out of the macOS `ContentView` in I4 (#98) so the iOS field completes
/// from exactly the same words; the Mac's behaviour is unchanged. The assembly
/// is a pure function of its inputs (``build(_:)``), and
/// ``SessionLiveState/completionVocabulary(scripts:areaKeys:)`` gathers those
/// inputs from the live state.
public enum CompletionVocabularyBuilder {
    /// Everything the vocabulary is built from, as plain values.
    public struct Inputs: Sendable, Equatable {
        public var groupMembers: [String]
        public var roomName: String?
        /// Room exit keys as GMCP sends them (`n`, `se`, `u`, custom names).
        public var exits: [String]
        public var aliasVerbs: [String]
        public var plugins: PluginCommandIndex
        public var recentLines: [String]
        /// S&D's area keys for `runto`/`xrt` (empty without S&D).
        public var areaKeys: [String]
        /// dinv's item keywords for `wear`/`wield`/… (empty without dinv).
        public var itemKeywords: [String]

        public init(
            groupMembers: [String] = [],
            roomName: String? = nil,
            exits: [String] = [],
            aliasVerbs: [String] = [],
            plugins: PluginCommandIndex = .empty,
            recentLines: [String] = [],
            areaKeys: [String] = [],
            itemKeywords: [String] = []
        ) {
            self.groupMembers = groupMembers
            self.roomName = roomName
            self.exits = exits
            self.aliasVerbs = aliasVerbs
            self.plugins = plugins
            self.recentLines = recentLines
            self.areaKeys = areaKeys
            self.itemKeywords = itemKeywords
        }
    }

    /// Build the vocabulary from `inputs`.
    public static func build(_ inputs: Inputs) -> CompletionVocabulary {
        // Player/people names — both context nouns and the recipient source
        // for directed channels (`tell <who>`, #31).
        let players = inputs.groupMembers
        var context = players
        if let roomName = inputs.roomName {
            context += InputCompletion.harvestWords(from: [roomName], minLength: 3)
        }
        // The bundled list, then the user's alias verbs, then installed
        // plugins' command verbs (#31), deduped case-insensitively.
        var seenVerb = Set<String>()
        let verbs = (completionVerbs + inputs.aliasVerbs + inputs.plugins.verbs)
            .filter { seenVerb.insert($0.lowercased()).inserted }
        return CompletionVocabulary(
            contextWords: context,
            recentWords: InputCompletion.harvestWords(from: inputs.recentLines),
            verbs: verbs,
            playerWords: players,
            argumentSources: argumentSources(inputs),
            broadcastChannels: CommandHistory.broadcastChannels,
            directedChannels: CommandHistory.directedChannels,
            pluginSubcommands: inputs.plugins.subcommands
        )
    }

    /// Per-verb argument sources (#32): exits from GMCP, the spell list,
    /// S&D's area keys and dinv's item keywords.
    private static func argumentSources(_ inputs: Inputs) -> [CommandArgumentKind: [String]] {
        var sources: [CommandArgumentKind: [String]] = [:]
        if !inputs.exits.isEmpty {
            sources[.exit] = inputs.exits.map { directionNames[$0.lowercased()] ?? $0 }
        }
        sources[.spell] = AardwolfSpells.all // `cast <spell>` (#32)
        sources[.area] = inputs.areaKeys // `runto`/`xrt <area>` (#32 A)
        sources[.item] = inputs.itemKeywords // `wear`/`wield`/… (#32 B)
        return sources
    }

    /// Exit abbreviation → full direction name, so `open nor` → `north` (#32).
    static let directionNames: [String: String] = [
        "n": "north", "s": "south", "e": "east", "w": "west", "u": "up", "d": "down",
        "ne": "northeast", "nw": "northwest", "se": "southeast", "sw": "southwest"
    ]

    /// First-word completion verbs: the full bundled Aardwolf command list
    /// (#31) and the channel names (so `gos` → `gossip`), deduped. The user's
    /// aliases and loaded plugins' command words union in via ``build(_:)``.
    public static let completionVerbs: [String] = {
        var seen = Set<String>()
        return (AardwolfCommands.all + Array(CommandHistory.communicationCommands))
            .filter { seen.insert($0.lowercased()).inserted }
    }()
}

public extension SessionLiveState {
    /// The current completion vocabulary, from the live GMCP state, the
    /// recent-output buffer, the plugin and item caches, and `scripts`' alias
    /// verbs. Cheap enough to call on every keystroke (the ghost hint).
    func completionVocabulary(scripts: ScriptsModel, areaKeys: [String] = []) -> CompletionVocabulary {
        let state = gmcp.state
        return CompletionVocabularyBuilder.build(.init(
            groupMembers: state.group?.members?.map(\.name) ?? [],
            roomName: state.room?.name,
            exits: state.room?.exits.map { Array($0.keys) } ?? [],
            aliasVerbs: scripts.aliases.compactMap(\.pattern.leadingVerb),
            plugins: pluginCommands.index,
            recentLines: recentLines.snapshot,
            areaKeys: areaKeys,
            itemKeywords: itemCompletions.keywords
        ))
    }
}
