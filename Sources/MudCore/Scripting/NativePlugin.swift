import Foundation

/// Identity and display metadata for a ``NativePlugin``.
///
/// `id` is the stable handle other plugins target with `CallPlugin(id, …)`
/// and the key the host toggles enable/disable on; the rest is for the
/// Plugins window.
public struct NativePluginMetadata: Sendable, Equatable {
    public let id: String
    public let name: String
    public let author: String
    public let version: String
    public let summary: String

    public init(
        id: String,
        name: String,
        author: String = "Proteles",
        version: String = "1.0",
        summary: String = ""
    ) {
        self.id = id
        self.name = name
        self.author = author
        self.version = version
        self.summary = summary
    }
}

/// Human-readable help for a ``NativePlugin``, shown in the Plugins window
/// when its row is selected: a short overview plus the commands it enables.
public struct NativePluginHelp: Sendable, Equatable {
    /// One command the plugin handles: its syntax and what it does.
    public struct Command: Sendable, Equatable, Identifiable {
        public let syntax: String
        public let summary: String
        public var id: String {
            syntax
        }

        public init(syntax: String, summary: String) {
            self.syntax = syntax
            self.summary = summary
        }
    }

    public var overview: String
    public var commands: [Command]

    public init(overview: String = "", commands: [Command] = []) {
        self.overview = overview
        self.commands = commands
    }

    /// No help (the default for plugins that don't provide any).
    public static let none = NativePluginHelp()
}

/// A registered native plugin's display info + live enabled state — what the
/// Plugins window needs to list and describe it.
public struct NativePluginInfo: Sendable, Equatable {
    public let metadata: NativePluginMetadata
    public let help: NativePluginHelp
    public let enabled: Bool
}

/// Cross-plugin facts the registry pre-answers once per GMCP dispatch and
/// hands to every plugin (#55). Native plugins are value types folded in
/// registration order — one plugin can't query another mid-fold — so facts
/// that *would* be a `CallPlugin` in MUSHclient (the reference soundpack asks
/// the chat plugin `checkIfMuted(player)` before playing a channel cue) are
/// answered up front by the registry via the same ``NativePlugin/call(_:_:)``
/// surface and passed in here.
public struct GMCPDispatchContext: Sendable, Equatable {
    /// `comm.channel` only: Chat Echo has the sending player muted, so
    /// sound/speech consumers should suppress their cues exactly like the
    /// echo itself is suppressed. Always false for other packages.
    public var speakerMuted: Bool
    /// `comm.channel` decoded once and filtered through the enabled native
    /// Text Substitution plugin, matching the reference plugin sequence.
    public var communication: CommChannel?
    public var communicationLine: Line?
    public var isClanDonation: Bool

    public init(
        speakerMuted: Bool = false,
        communication: CommChannel? = nil,
        communicationLine: Line? = nil,
        isClanDonation: Bool = false
    ) {
        self.speakerMuted = speakerMuted
        self.communication = communication
        self.communicationLine = communicationLine
        self.isClanDonation = isClanDonation
    }
}

/// A self-contained, *native* (Swift) Proteles plugin: a value-type reducer
/// that participates in the same effect pipeline as Lua plugins (ARCHITECTURE.md
/// §7.6). It owns commands, reacts to incoming lines and GMCP, and exposes
/// callable entry points for other plugins — but, like the trigger/alias/
/// timer engines, it only *decides* (returns ``ScriptEffect``s); the host
/// applies them. That keeps each plugin unit-testable without UI, network,
/// or Lua.
///
/// Every hook has a default, so a plugin implements only what it needs (a
/// command-only plugin overrides just ``handleCommand(_:)``). Plugins are
/// held by a ``NativePluginRegistry`` inside ``ScriptEngine`` and can be
/// enabled/disabled and listed in the Plugins window alongside imported
/// `.xml` plugins.
public protocol NativePlugin: Sendable {
    /// Stable identity + display metadata.
    var metadata: NativePluginMetadata { get }

    /// Overview + command list shown in the Plugins window. Default: empty.
    var help: NativePluginHelp { get }

    /// One-time setup (≈ MUSHclient `OnPluginInstall`), run when the plugin
    /// is registered or re-enabled. Default: no effects.
    mutating func install() -> [ScriptEffect]

    /// Run when the session connects (≈ `OnPluginConnect`). Fires on TCP
    /// connect — *before* auto-login — so use it only for out-of-band setup
    /// (telnet sub-negotiations, GMCP). Do NOT emit `.send`/`.execute` here:
    /// a game command sent pre-login is consumed as the name/password and
    /// breaks login. Defer game commands to a post-login signal (e.g. the
    /// first `room.info`). Default: none.
    mutating func connect() -> [ScriptEffect]

    /// Handle a typed command. Return `nil` to leave the input unhandled
    /// (it is sent to the MUD as usual); return an effect list — possibly
    /// empty — to *consume* the input (it is NOT sent) and apply those
    /// effects. Default: unhandled.
    mutating func handleCommand(_ input: String) -> [ScriptEffect]?

    /// React to an incoming styled line: a gag decision, effects, and/or a
    /// rewritten replacement line (text substitution). The plugin reads
    /// `line.text`/`line.runs` and may return `replacement` preserving the
    /// line's id/timestamp. Default: pass through (no gag, no effects).
    mutating func onLine(_ line: Line) -> ScriptEngine.LineDisposition

    /// Whether this plugin currently wants ``SemanticEvent``s (#82).
    ///
    /// Checked **before** any classification runs, and it is the guard that
    /// keeps the semantic layer free when nothing is listening. The previous
    /// wiring attempt classified first and let plugins decide afterwards, which
    /// meant 48 regexes per displayed line even with the soundpack muted — a
    /// measured regression in kill bursts (see S0A_WIRING_PROPOSAL.md).
    ///
    /// Answer cheaply and from already-known state. A plugin that is muted or
    /// idle should answer `false` so the work is skipped entirely. Default:
    /// `false` — a plugin opts in.
    var wantsSemanticEvents: Bool { get }

    /// React to a classified ``SemanticEvent``.
    ///
    /// Only called when ``wantsSemanticEvents`` is `true`. Events are produced
    /// once, from the built-in vocabulary, so a plugin no longer matches text
    /// itself. Default: no effects.
    mutating func onSemanticEvent(_ event: SemanticEvent) -> [ScriptEffect]

    /// React to a change in the actionable state (S0b, #84): `changed` names
    /// the entities that changed, and is never empty. Not called for a
    /// feed-status change alone. Default: no effects.
    mutating func onStateChange(
        _ state: ActionableState, changed: Set<ActionableState.Entity>
    ) -> [ScriptEffect]

    /// React to a broadcast from the native mapper, as a Lua plugin's
    /// `OnPluginBroadcast` does for the "GMCP Mapper" plugin: 999 is
    /// `kinda_busy` while a walk runs and `ok_you_can_go_now` once it ends.
    /// Default: no effects.
    mutating func onMapperBroadcast(id: Int, text: String) -> [ScriptEffect]

    /// Apply this plugin's output filter to a structured channel line before
    /// capture/echo. Only Text Substitution overrides this hook.
    func transformCommunicationLine(_ line: Line) -> Line?

    /// React to a GMCP package update (`package` is the lowercased name,
    /// `json` its decoded payload). Default: no effects.
    mutating func onGMCP(package: String, json: String) -> [ScriptEffect]

    /// Context-aware variant of ``onGMCP(package:json:)``: `context` carries
    /// the registry's pre-answered cross-plugin facts (e.g. "this channel
    /// line's speaker is muted"). Default: delegates to the plain variant, so
    /// plugins that don't care implement only that one.
    mutating func onGMCP(
        package: String, json: String, context: GMCPDispatchContext
    ) -> [ScriptEffect]

    /// Synchronous callable entry points for `CallPlugin(id, fn, …)` from
    /// other plugins (the "usable by other plugins" surface). Default: none.
    func call(_ function: String, _ arguments: [LuaValue]) -> [LuaValue]

    /// The plugin's serialized state to persist per world (e.g. a user's
    /// substitution rules). `nil` means nothing to persist. Default: nil.
    var persistentState: Data? { get }

    /// Restore state previously produced by ``persistentState`` (called when
    /// a world loads). Default: no-op.
    mutating func restore(from data: Data)
}

public extension NativePlugin {
    var help: NativePluginHelp {
        .none
    }

    mutating func install() -> [ScriptEffect] {
        []
    }

    mutating func connect() -> [ScriptEffect] {
        []
    }

    mutating func handleCommand(_: String) -> [ScriptEffect]? {
        nil
    }

    mutating func onLine(_: Line) -> ScriptEngine.LineDisposition {
        .init()
    }

    var wantsSemanticEvents: Bool {
        false
    }

    mutating func onSemanticEvent(_: SemanticEvent) -> [ScriptEffect] {
        []
    }

    mutating func onStateChange(
        _: ActionableState,
        changed _: Set<ActionableState.Entity>
    ) -> [ScriptEffect] {
        []
    }

    mutating func onMapperBroadcast(id _: Int, text _: String) -> [ScriptEffect] {
        []
    }

    func transformCommunicationLine(_ line: Line) -> Line? {
        line
    }

    mutating func onGMCP(package _: String, json _: String) -> [ScriptEffect] {
        []
    }

    mutating func onGMCP(
        package: String, json: String, context _: GMCPDispatchContext
    ) -> [ScriptEffect] {
        onGMCP(package: package, json: json)
    }

    func call(_: String, _: [LuaValue]) -> [LuaValue] {
        []
    }

    var persistentState: Data? {
        nil
    }

    mutating func restore(from _: Data) {}
}

/// Holds the registered native plugins and folds session events across the
/// enabled ones (commands, lines, GMCP, calls). A value type owned by
/// ``ScriptEngine``; registration, enable/disable, and listing are pure
/// mutations, so the whole host is testable in isolation.
public struct NativePluginRegistry: Sendable {
    private struct Entry {
        var plugin: any NativePlugin
        var enabled: Bool
        let defaultEnabled: Bool
    }

    private var entries: [Entry] = []

    public init() {}

    /// Register a plugin. When `enabled`, its ``NativePlugin/install()``
    /// effects are returned so the host can apply them.
    @discardableResult
    public mutating func register(_ plugin: any NativePlugin, enabled: Bool = true) -> [ScriptEffect] {
        var plugin = plugin
        let effects = enabled ? plugin.install() : []
        entries.append(Entry(plugin: plugin, enabled: enabled, defaultEnabled: enabled))
        return effects
    }

    /// Enable/disable a plugin by id. Re-enabling re-runs `install()`.
    @discardableResult
    public mutating func setEnabled(_ enabled: Bool, id: String) -> [ScriptEffect] {
        guard let index = entries.firstIndex(where: { $0.plugin.metadata.id == id }) else { return [] }
        let wasEnabled = entries[index].enabled
        entries[index].enabled = enabled
        return (enabled && !wasEnabled) ? entries[index].plugin.install() : []
    }

    /// The registered plugins' info + current enabled state, in registration
    /// order (drives the Plugins window listing).
    public var listing: [NativePluginInfo] {
        entries.map {
            NativePluginInfo(metadata: $0.plugin.metadata, help: $0.plugin.help, enabled: $0.enabled)
        }
    }

    /// Whether a registered native plugin is currently enabled.
    public func isEnabled(id: String) -> Bool {
        entries.first { $0.plugin.metadata.id == id }?.enabled ?? false
    }

    /// Tell the enabled plugin of type `P` something only it understands.
    public mutating func update<P: NativePlugin>(
        _: P.Type, _ change: (inout P) -> [ScriptEffect]
    ) -> [ScriptEffect] {
        guard let index = entries.firstIndex(where: { $0.enabled && $0.plugin is P }),
              var plugin = entries[index].plugin as? P
        else { return [] }
        let effects = change(&plugin)
        entries[index].plugin = plugin
        return effects
    }

    /// Fire `connect()` on every enabled plugin, concatenating effects.
    public mutating func connect() -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        for index in entries.indices where entries[index].enabled {
            effects.append(contentsOf: entries[index].plugin.connect())
        }
        return effects
    }

    /// Offer a typed command to each enabled plugin in order; the first to
    /// claim it wins. `nil` means no plugin handled it (send verbatim).
    public mutating func handleCommand(_ input: String) -> [ScriptEffect]? {
        for index in entries.indices where entries[index].enabled {
            if let effects = entries[index].plugin.handleCommand(input) { return effects }
        }
        return nil
    }

    /// Fold an incoming line through every enabled plugin in registration
    /// order: gags OR together, effects concatenate, and a plugin's
    /// rewritten line is fed to the next (a substitution pipeline).
    public mutating func onLine(_ line: Line) -> ScriptEngine.LineDisposition {
        var disposition = ScriptEngine.LineDisposition()
        var current = line
        for index in entries.indices where entries[index].enabled {
            let result = entries[index].plugin.onLine(current)
            if result.gag { disposition.gag = true }
            disposition.effects.append(contentsOf: result.effects)
            if let replacement = result.replacement { current = replacement }
        }
        if current != line { disposition.replacement = current }
        return disposition
    }

    /// Whether any *enabled* plugin currently wants semantic events. Cheap
    /// enough to ask per line, and the check that makes classification free
    /// when nothing is listening.
    public var wantsSemanticEvents: Bool {
        entries.contains { $0.enabled && $0.plugin.wantsSemanticEvents }
    }

    /// Indices of enabled plugins that currently want semantic events.
    private var listeningIndices: [Int] {
        entries.indices.filter { entries[$0].enabled && entries[$0].plugin.wantsSemanticEvents }
    }

    /// Fan a classified semantic event to the enabled plugins that asked for
    /// them, concatenating effects.
    public mutating func onSemanticEvent(_ event: SemanticEvent) -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        // Collapsed into one predicate deliberately: a multiline `for … where`
        // puts the brace on its own line for swiftformat, which swiftlint's
        // `opening_brace` then rejects (CLAUDE.md gotcha).
        for index in listeningIndices {
            effects.append(contentsOf: entries[index].plugin.onSemanticEvent(event))
        }
        return effects
    }

    /// Deliver an *emitted* event — one a trigger or a notification raised,
    /// not one classified from the stream — to **every** enabled plugin
    /// (S1 step 5). ``wantsSemanticEvents`` is a cost guard in front of
    /// classification (D-127 (1)), not routing: a muted soundpack doesn't
    /// want the stream classified, but must still hear a notification's
    /// sound (D-127 (4)). Each plugin applies its own policy, mute included.
    public mutating func emit(_ event: SemanticEvent) -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        for index in entries.indices where entries[index].enabled {
            effects.append(contentsOf: entries[index].plugin.onSemanticEvent(event))
        }
        return effects
    }

    /// Tell every enabled plugin which entities of the actionable state
    /// changed (S0b item 1), concatenating effects.
    public mutating func onStateChange(
        _ state: ActionableState, changed: Set<ActionableState.Entity>
    ) -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        for index in entries.indices where entries[index].enabled {
            effects.append(contentsOf: entries[index].plugin.onStateChange(state, changed: changed))
        }
        return effects
    }

    /// Fan a native-mapper broadcast to every enabled plugin, concatenating
    /// effects.
    public mutating func onMapperBroadcast(id: Int, text: String) -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        for index in entries.indices where entries[index].enabled {
            effects.append(contentsOf: entries[index].plugin.onMapperBroadcast(id: id, text: text))
        }
        return effects
    }

    /// Fan a GMCP update to every enabled plugin, concatenating effects. The
    /// dispatch context is pre-answered once (cross-plugin facts — see
    /// ``GMCPDispatchContext``) and handed to every plugin.
    ///
    /// Then, if anything listens, the packet is classified once and its events
    /// fanned through ``onSemanticEvent(_:)`` — the GMCP half of the layer's
    /// single input, beside the displayed-line half in `ScriptEngine.process`
    /// (S1 step 1, D-127). The Chat Echo verdict from the context keeps a muted
    /// speaker's channel line from producing an event at all.
    public mutating func onGMCP(package: String, json: String) -> [ScriptEffect] {
        let context = dispatchContext(package: package, json: json)
        var effects: [ScriptEffect] = []
        for index in entries.indices where entries[index].enabled {
            effects.append(
                contentsOf: entries[index].plugin
                    .onGMCP(package: package, json: json, context: context)
            )
        }
        guard wantsSemanticEvents else { return effects }
        let events = context.communication.map {
            SemanticClassifier.events(forChannel: $0, speakerMuted: context.speakerMuted)
        } ?? SemanticClassifier.events(forGMCP: package, json: json, speakerMuted: context.speakerMuted)
        for event in events {
            effects.append(contentsOf: onSemanticEvent(event))
        }
        return effects
    }

    /// Pre-answer the cross-plugin facts for one GMCP dispatch: for a
    /// `comm.channel` line, ask Chat Echo whether the speaker is muted (the
    /// reference soundpack's `CallPlugin(chat, "checkIfMuted", player)`,
    /// answered through the same ``NativePlugin/call(_:_:)`` surface). A
    /// disabled/absent Chat Echo answers nothing → not muted, exactly like
    /// the reference's non-zero `CallPlugin` rc.
    private func dispatchContext(package: String, json: String) -> GMCPDispatchContext {
        guard package.lowercased() == "comm.channel",
              let comm = try? JSONDecoder().decode(CommChannel.self, from: Data(json.utf8))
        else { return GMCPDispatchContext() }
        let verdict = comm.player.isEmpty ? [] : call(
            id: ChatEcho.pluginID, function: "checkIfMuted", arguments: [.string(comm.player)]
        )
        var line: Line? = AardwolfColor.styledLine(from: comm.msg)
        for entry in entries where entry.enabled {
            if let current = line { line = entry.plugin.transformCommunicationLine(current) }
        }
        let donation = line?.text.range(
            of: #"^CLAN ANNOUNCEMENT: [A-Za-z]+ has donated"#,
            options: .regularExpression
        ) != nil
        return GMCPDispatchContext(
            speakerMuted: verdict.first == .boolean(true),
            communication: comm,
            communicationLine: line,
            isClanDonation: donation
        )
    }

    /// Route a `CallPlugin`-style call to an enabled plugin by id. Returns
    /// an empty result for an unknown/disabled id or unknown function.
    public func call(id: String, function: String, arguments: [LuaValue]) -> [LuaValue] {
        guard let entry = entries.first(where: { $0.plugin.metadata.id == id && $0.enabled }) else {
            return []
        }
        return entry.plugin.call(function, arguments)
    }

    // MARK: - Persistence

    /// A plugin's serialized state by id (`nil` if unknown or no state).
    public func persistentState(id: String) -> Data? {
        entries.first { $0.plugin.metadata.id == id }?.plugin.persistentState
    }

    /// Restore saved state into the matching registered plugins (by id).
    public mutating func restore(states: [String: Data]) {
        for index in entries.indices {
            if let data = states[entries[index].plugin.metadata.id] {
                entries[index].plugin.restore(from: data)
            }
        }
    }

    /// Apply one profile's persisted enabled/disabled flags. Missing ids reset
    /// to their registration-time default, rather than inheriting the previous
    /// profile's live state.
    @discardableResult
    public mutating func applyEnabled(_ enabledByID: [String: Bool]) -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        for index in entries.indices {
            let enabled = enabledByID[entries[index].plugin.metadata.id]
                ?? entries[index].defaultEnabled
            let wasEnabled = entries[index].enabled
            entries[index].enabled = enabled
            if enabled, !wasEnabled {
                effects.append(contentsOf: entries[index].plugin.install())
            }
        }
        return effects
    }
}
