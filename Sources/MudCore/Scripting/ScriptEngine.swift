import Foundation

/// Ties the scripting layer to a live session: owns a ``LuaRuntime`` and a
/// ``TriggerEngine``, runs incoming lines through the triggers, executes matched
/// scripts with their captures bound, and reports what the host should do
/// (ARCHITECTURE.md §8.6). Pure decision-making — it returns ``ScriptEffect``s + a gag
/// decision rather than touching the network/scrollback, so it stays testable
/// without a live session; the host (``SessionController``) applies the result.
public actor ScriptEngine {
    let runtime: LuaRuntime
    var triggers = TriggerEngine()
    var aliases = AliasEngine()
    var timers = TimerEngine()
    /// Name → id for runtime/declarative automations, so MUSHclient
    /// `EnableTrigger`/`DeleteTrigger`/`AddTriggerEx`-by-name + `EnableTimer`
    /// resolve. Populated on plugin load + dynamic add.
    var triggerIDsByName: [String: UUID] = [:]
    var timerIDsByName: [String: UUID] = [:]
    var aliasIDsByName: [String: UUID] = [:]
    /// Set when a plugin scheduled a `DoAfter`/`AddTimer` one-shot, so the
    /// session re-arms its timer loop (it idles when no timers remain).
    var didScheduleTimer = false
    /// Native (Swift) plugins folded into the same pipeline as Lua plugins.
    /// Module-internal so the automation extension's reload helpers can reach it.
    var nativePlugins = NativePluginRegistry()
    /// The actionable-state model (S0b, #84), fed at the line and GMCP seams
    /// in `ScriptEngine+State.swift`; its keyword book loads from `keywordSources`.
    var stateTracker = ActionableStateTracker()
    var keywordSources = MobKeywordSources.standard()
    /// Where the floor-item keyword book loads from (S0b item 7).
    var floorKeywordStore = FloorKeywordOverrideStore.standard()
    /// When true, automations are paused: typed input is sent verbatim,
    /// incoming lines pass through, and timers don't fire (Note mode).
    /// Internal (not private): the accessors live in `ScriptEngine+Console`
    /// (file-length budget).
    var suspended = false
    /// Ids of MUSHclient plugins currently loaded, in load order (drives
    /// lifecycle callbacks and the GMCP→`OnPluginBroadcast` bridge).
    var loadedPluginIDs: [String] = []
    /// Plugin id → display name, for attributing a script's timing to the
    /// plugin it belongs to (`docs/plans/PER_PLUGIN_ATTRIBUTION_PROPOSAL.md`).
    /// Kept here so the lookup is one dictionary read on this actor — no
    /// round-trip to the runtime per script.
    var pluginNames: [String: String] = [:]
    /// Where this engine's timing samples go. The process-wide probe in
    /// production; a private instance under test, so an end-to-end attribution
    /// test cannot be drained by a parallel session test's `flushBurst()`.
    var probe: PerformanceProbe = .shared
    /// Guard for `OnPluginListChanged`, matching MUSHclient's non-recursive
    /// broadcast. Plugins may mutate the plugin list from that callback.
    var firingPluginListChanged = false
    /// Trigger/alias/timer id → owning plugin id, so a fired automation's
    /// script runs in its plugin's environment. Absent ⇒ a user automation
    /// (runs in the shared globals).
    var automationOwners: [UUID: String] = [:]
    /// Set whenever the trigger/alias/timer set changes, so the runtime's
    /// introspection mirror is re-projected before the next script reads it
    /// (`GetTriggerInfo`/`GetPluginTriggerList`/…). Starts true so the first
    /// read projects. See ``syncAutomationSnapshot``.
    var automationDirty = true

    /// Set by a fired trigger's script calling `StopEvaluatingTriggers` to halt
    /// the rest of the current line's trigger evaluation. ``process`` clears it
    /// before each line and breaks the firing loop once it's set, so the
    /// remaining (lower-priority) firings don't run — MUSHclient's behaviour, as
    /// faithfully as a collect-then-fire pipeline allows (firings already run
    /// inline per-firing in sequence order).
    var stopTriggerEvaluation = false

    /// The well-known id of the Aardwolf GMCP-handler plugin. Native GMCP is
    /// handled in Swift, but plugins gate `OnPluginBroadcast` on this id, so
    /// the bridge synthesises broadcasts as if they came from it.
    private static let gmcpHandlerID = "3e7dedbe37e44942dd46d264"

    public init(runtime: LuaRuntime) {
        self.runtime = runtime
    }

    /// Build an engine with a fresh sandboxed runtime.
    public init() throws {
        runtime = try LuaRuntime()
    }

    // MARK: - Triggers

    public func addTrigger(_ trigger: Trigger) throws {
        try triggers.add(trigger)
    }

    public func removeTrigger(id: UUID) {
        triggers.remove(id: id)
    }

    /// Atomically replace a trigger (remove + re-add in one actor call) — not
    /// separate `removeTrigger`/`addTrigger`, whose two `await`s can interleave
    /// with other edit tasks and leave duplicate same-id registrations.
    public func updateTrigger(_ trigger: Trigger) {
        triggers.remove(id: trigger.id)
        try? triggers.add(trigger)
    }

    public func setTriggerEnabled(_ enabled: Bool, id: UUID) {
        triggers.setEnabled(enabled, id: id)
    }

    public func setTriggerGroupEnabled(_ enabled: Bool, group: String) {
        triggers.setGroupEnabled(enabled, group: group)
    }

    public var triggerList: [Trigger] {
        triggers.allTriggers
    }

    // MARK: - Aliases

    public func addAlias(_ alias: Alias) throws {
        try aliases.add(alias)
    }

    public func removeAlias(id: UUID) {
        aliases.remove(id: id)
    }

    /// Atomically replace an alias (see ``updateTrigger(_:)`` for why).
    public func updateAlias(_ alias: Alias) {
        aliases.remove(id: alias.id)
        try? aliases.add(alias)
    }

    public func setAliasEnabled(_ enabled: Bool, id: UUID) {
        aliases.setEnabled(enabled, id: id)
    }

    public func setAliasGroupEnabled(_ enabled: Bool, group: String) {
        aliases.setGroupEnabled(enabled, group: group)
    }

    public var aliasList: [Alias] {
        aliases.allAliases
    }

    // MARK: - Timers

    @discardableResult
    public func addTimer(_ timer: MudTimer, now: Date = Date()) throws -> UUID {
        try timers.add(timer, now: now)
    }

    public func removeTimer(id: UUID) {
        timers.remove(id: id)
    }

    /// Atomically replace a timer (see ``updateTrigger(_:)`` for why).
    public func updateTimer(_ timer: MudTimer, now: Date = Date()) {
        timers.remove(id: timer.id)
        _ = try? timers.add(timer, now: now)
    }

    public func setTimerEnabled(_ enabled: Bool, id: UUID) {
        timers.setEnabled(enabled, id: id)
    }

    public func setTimerGroupEnabled(_ enabled: Bool, group: String) {
        timers.setGroupEnabled(enabled, group: group)
    }

    public var timerList: [MudTimer] {
        timers.allTimers
    }

    /// The earliest instant a timer is due, or `nil` when none are
    /// scheduled. The host sleeps until this, then calls ``fireDueTimers``.
    public func nextTimerDeadline() -> Date? {
        timers.nextDeadline()
    }

    /// Fire every timer due at `now`, collecting effects for engine-only callers.
    /// SessionController applies each timer separately so lifecycle effects
    /// take effect before the next callback runs.
    public func fireDueTimers(at now: Date = Date()) async -> [ScriptEffect] {
        var effects: [ScriptEffect] = []
        for id in dueTimerIDs(at: now) {
            await effects.append(contentsOf: fireTimer(id: id, at: now))
        }
        return effects
    }

    // MARK: - Native plugins

    /// Register a native (Swift) plugin. Returns its `install()` effects so
    /// the host can apply them (typically empty at app-setup time).
    @discardableResult
    public func registerNativePlugin(_ plugin: any NativePlugin, enabled: Bool = true) -> [ScriptEffect] {
        nativePlugins.register(plugin, enabled: enabled)
    }

    /// Enable/disable a native plugin by id (re-enabling re-runs `install()`).
    @discardableResult
    public func setNativePluginEnabled(_ enabled: Bool, id: String) -> [ScriptEffect] {
        nativePlugins.setEnabled(enabled, id: id)
    }

    /// Registered native plugins' info + enabled state (Plugins window).
    public func nativePluginListing() -> [NativePluginInfo] {
        nativePlugins.listing
    }

    /// Whether a registered native plugin is currently enabled.
    public func isNativePluginEnabled(id: String) -> Bool {
        nativePlugins.isEnabled(id: id)
    }

    /// Route a `CallPlugin`-style call to a native plugin by id.
    public func callNativePlugin(id: String, function: String, arguments: [LuaValue]) -> [LuaValue] {
        nativePlugins.call(id: id, function: function, arguments: arguments)
    }

    /// On session connect: reset the actionable state, then fire `connect()`
    /// on enabled native plugins.
    public func connectNativePlugins() -> [ScriptEffect] {
        resetActionableState() + nativePlugins.connect()
    }

    /// A native plugin's serialized state (for persistence).
    public func nativePluginState(id: String) -> Data? {
        nativePlugins.persistentState(id: id)
    }

    /// Restore saved per-world state into registered native plugins.
    public func restoreNativePluginStates(_ states: [String: Data]) {
        nativePlugins.restore(states: states)
    }

    /// Apply persisted enabled/disabled flags to registered native plugins.
    @discardableResult
    public func applyNativePluginEnabled(_ enabledByID: [String: Bool]) -> [ScriptEffect] {
        nativePlugins.applyEnabled(enabledByID)
    }

    // MARK: - Bulk load

    /// Load a persisted ``ScriptDocument`` into the live engines. Invalid
    /// entries (e.g. a malformed regex) are skipped rather than aborting the
    /// whole load, so one bad rule can't disable a user's entire script set.
    public func load(_ document: ScriptDocument, now: Date = Date()) {
        for trigger in document.triggers {
            try? triggers.add(trigger)
        }
        for alias in document.aliases {
            try? aliases.add(alias)
        }
        for timer in document.timers {
            _ = try? timers.add(timer, now: now)
        }
    }

    /// Replace the whole automation set with `document`'s (e.g. on world change);
    /// runtime-only automations clear with the old set. Lua globals/handlers stay
    /// intact — only the trigger/alias/timer tables reset; host restarts the loop.
    public func reload(_ document: ScriptDocument, now: Date = Date()) async {
        triggers = TriggerEngine()
        aliases = AliasEngine()
        timers = TimerEngine()
        loadedPluginIDs.removeAll()
        pluginNames.removeAll()
        firingPluginListChanged = false
        automationOwners.removeAll()
        automationDirty = true
        await runtime.clearPluginEnvironments()
        load(document, now: now)
    }

    // MARK: - Plugins

    /// Load a parsed MUSHclient plugin: own Lua env, scoped variables + context,
    /// compat shim, run its `<script>`, register its (owner-tagged) automations,
    /// then `OnPluginInstall`. Returns the install effects.
    @discardableResult
    public func loadPlugin(
        _ plugin: MUSHclientPlugin,
        context: PluginContext? = nil
    ) async -> [ScriptEffect] {
        var resolved = context ?? PluginContext(pluginID: plugin.id, pluginName: plugin.name)
        // Carry the plugin's version so `GetPluginInfo(id, 19)` resolves (some
        // plugins print it on install and concat-crash on a nil otherwise).
        resolved.version = plugin.version
        resolved.pluginDescription = plugin.pluginDescription
        if resolved.pluginName.isEmpty {
            resolved.pluginName = plugin.name
        }
        await runtime.createPluginEnvironment(plugin.id)
        await runtime.setPluginContext(resolved)
        try? await runtime.loadCompatShim()

        // Register any AddTriggerEx/AddAlias/AddTimer/DoAfter issued while the
        // script loads (owner-scoped, so callbacks run in this plugin's env).
        var effects = await consumeRegistrations(
            runtime.loadPluginScript(plugin.script, pluginID: plugin.id),
            owner: plugin.id
        )
        for trigger in plugin.triggers {
            try? triggers.add(trigger)
            automationOwners[trigger.id] = plugin.id
            if let name = trigger.name {
                triggerIDsByName[name] = trigger.id
            }
        }
        for alias in plugin.aliases {
            try? aliases.add(alias)
            automationOwners[alias.id] = plugin.id
            if let name = alias.name {
                aliasIDsByName[name] = alias.id
            }
        }
        for timer in plugin.timers {
            _ = try? timers.add(timer)
            automationOwners[timer.id] = plugin.id
            if let name = timer.label {
                timerIDsByName[name] = timer.id
            }
        }
        if !loadedPluginIDs.contains(plugin.id) {
            loadedPluginIDs.append(plugin.id)
        }
        pluginNames[plugin.id] = resolved.pluginName
        // The XML-declared triggers/aliases/timers above register directly (not
        // via applyAutomationEffect), so flag the introspection mirror stale.
        automationDirty = true
        // OnPluginInstall commonly registers triggers/aliases/timers (dinv does
        // at init); consume those registrations too rather than leaking them.
        await effects.append(contentsOf: consumeRegistrations(
            runtime.callPluginCallback(plugin.id, "OnPluginInstall"),
            owner: plugin.id
        ))
        return effects
    }

    /// Fire `OnPluginConnect` on every loaded plugin (in its own env).
    public func connectPlugins() async -> [ScriptEffect] {
        await fireCallbackOnAll("OnPluginConnect")
    }

    /// Fire `OnPluginSaveState`, `OnPluginDisconnect`, then `OnPluginClose` on
    /// every loaded plugin (the host persists the variable snapshot separately).
    public func disconnectPlugins() async -> [ScriptEffect] {
        var effects = await fireCallbackOnAll("OnPluginSaveState")
        await effects.append(contentsOf: fireCallbackOnAll("OnPluginDisconnect"))
        await effects.append(contentsOf: fireCallbackOnAll("OnPluginClose"))
        return effects
    }

    /// Fire `OnPluginSaveState` on every loaded plugin without disconnecting —
    /// MUSHclient also saves state outside disconnect (world save, autosave).
    /// Called on app termination so quitting while connected doesn't lose
    /// plugin state changed since connect (`ldb on` was lost this way).
    public func savePluginState() async -> [ScriptEffect] {
        await fireCallbackOnAll("OnPluginSaveState")
    }

    /// Invoke a plugin lifecycle callback (`OnPluginConnect`, … ) by name.
    @discardableResult
    public func callGlobal(_ name: String, _ arguments: [LuaValue] = []) async -> [ScriptEffect] {
        await runtime.callGlobal(name, arguments)
    }

    /// Fire a plugin's stored `async` callback with the HTTP response.
    public func completeHTTP(_ request: HTTPRequest, _ response: HTTPResponse) async -> [ScriptEffect] {
        await runtime.completeHTTPRequest(request, response)
    }

    /// Constrain `sqlite3.open` (the lsqlite3 binding) to `directory` — the
    /// per-profile world-data dir for the mapper DB + plugins' SQLite stores.
    /// `nil` re-closes file access.
    public func setSQLiteDirectory(_ directory: String?) async {
        await runtime.setSQLiteDirectory(directory)
    }

    // App-provided I/O hooks (dialog + clipboard) live in
    // `ScriptEngine+Providers.swift`.

    /// Install the accelerator registrar (plugin keybinds → MacroEngine).
    public func setAcceleratorRegistrar(_ registrar: (@Sendable (Macro) -> Void)?) async {
        await runtime.setAcceleratorRegistrar(registrar)
    }

    /// Register a helper library available to `require name`.
    public func registerModule(_ name: String, source: String) async {
        await runtime.registerModule(name, source: source)
    }

    /// Register several helper libraries at once.
    public func registerModules(_ modules: [String: String]) async {
        await runtime.registerModules(modules)
    }

    /// Set the directories `require`/`dofile` may read `.lua` files from.
    public func setModuleSearchPaths(_ paths: [String]) async {
        await runtime.setModuleSearchPaths(paths)
    }

    // MARK: - Input expansion

    /// Expand a typed line through the aliases → effects. No match is returned
    /// as passthrough, because typed input has already had command stacking
    /// applied by the session.
    public func expandInputForDispatch(_ input: String) async -> ScriptInputExpansion {
        // While suspended (Note mode), input goes straight to the MUD.
        if suspended {
            return .passthrough(input)
        }
        let firings = aliases.match(input)
        guard !firings.isEmpty else {
            // No user alias matched — offer the command to native plugins
            // before sending it verbatim.
            if let effects = nativePlugins.handleCommand(input) {
                return .effects(effects)
            }
            return .passthrough(input)
        }

        let effects = await expandAliasFirings(firings)
        return .effects(effects)
    }

    /// Expand a typed line through the aliases → effects. No match → sent
    /// verbatim. `.execute` re-dispatches each line through the session's full
    /// command pipeline (native `mapper`/S&D interception, then alias
    /// expansion); `.script` runs Lua; `.output` echoes locally.
    public func expandInput(_ input: String) async -> [ScriptEffect] {
        await expandInputForDispatch(input).effectsForCompatibility
    }

    private func expandAliasFirings(_ firings: [AliasFiring]) async -> [ScriptEffect] {
        // While suspended (Note mode), input goes straight to the MUD.
        var effects: [ScriptEffect] = []
        for firing in firings {
            guard let send = firing.send else { continue }
            switch firing.target {
            case .world:
                effects.append(.send(send))
            case .output:
                effects.append(.echo(send))
            case .script:
                await effects.append(contentsOf: runOwnedScript(
                    send,
                    owner: automationOwners[firing.aliasID],
                    matches: firing.match.captures,
                    named: firing.match.named
                ))
            case .execute:
                // MUSHclient's Execute: re-parse each line through the FULL
                // command pipeline, not a raw send. We emit `.execute` effects
                // (one per line) rather than re-matching aliases here, because a
                // client-only command like `mapper goto` is intercepted by the
                // session's dispatch path (`dispatchCommand`), not the alias
                // engine — re-expanding here would raw-send it to the MUD. The
                // session bounds `.execute` re-entrancy.
                for line in send.split(whereSeparator: { $0.isNewline }) {
                    effects.append(.execute(String(line)))
                }
            }
        }
        return effects
    }

    // The inbound-line `process(_:)` entry points live in
    // `ScriptEngine+Process.swift` (file-length budget).

    /// Project a GMCP message into the live `proteles.gmcp` table, fire its
    /// `gmcp.*` events, and (with MUSHclient plugins loaded) synthesise the
    /// handler's `OnPluginBroadcast(1, id, "GMCP", package)`. Returns effects.
    public func applyGMCP(package: String, json: String, owned: OwnedState? = nil) async -> [ScriptEffect] {
        var effects = await runtime.applyGMCP(package: package, json: json)
        await effects.append(contentsOf: fireCallbackOnAll("OnPluginBroadcast", [
            .number(1),
            .string(Self.gmcpHandlerID),
            .string("GMCP"),
            .string(package)
        ]))
        effects.append(contentsOf: ingestState(gmcpPackage: package, json: json, owned: owned))
        effects.append(contentsOf: nativePlugins.onGMCP(package: package, json: json))
        return effects
    }

    /// Offer a command about to be sent to every plugin's `OnPluginSend(text)`
    /// (MUSHclient's send hook). Returns whether it's `blocked` + the callbacks'
    /// effects (dinv's `dbot.execute` bypass: strip a `DINV_BYPASS` line, re-send
    /// bare, return false to drop the prefixed one).
    public func fireOnPluginSend(_ text: String) async -> (blocked: Bool, effects: [ScriptEffect]) {
        guard !suspended else { return (false, []) }
        await syncAutomationSnapshot() // OnPluginSend may read its own automation
        var effects: [ScriptEffect] = []
        var blocked = false
        for id in loadedPluginIDs {
            let (raw, allow) = await runtime.callPluginSend(id, text)
            effects.append(contentsOf: consumeRegistrations(raw, owner: id))
            if !allow {
                blocked = true
            }
        }
        return (blocked, effects)
    }

    /// Re-fire a GMCP `OnPluginBroadcast(1, handlerID, "GMCP", package)` for a
    /// package already in `proteles.gmcp` (no re-apply) — nudges a plugin loaded
    /// *after* its trigger package arrived (dinv inits on a char.base-while-active).
    public func deliverGMCPBroadcast(package: String) async -> [ScriptEffect] {
        await fireCallbackOnAll("OnPluginBroadcast", [
            .number(1),
            .string(Self.gmcpHandlerID),
            .string("GMCP"),
            .string(package)
        ])
    }

    /// Deliver a mapper broadcast (e.g. 500 `found_paths`, 501 `unfound_paths`)
    /// to every plugin's `OnPluginBroadcast`, as if the native mapper had
    /// called `BroadcastPlugin(id, text)`, and to the native plugins.
    public func deliverMapperBroadcast(id: Int, text: String) async -> [ScriptEffect] {
        await nativePlugins.onMapperBroadcast(id: id, text: text) + fireCallbackOnAll("OnPluginBroadcast", [
            .number(Double(id)),
            .string(Mapper.pluginID),
            .string("GMCP Mapper"),
            .string(text)
        ])
    }

    // MARK: - Scoped variables

    /// Hydrate the runtime's scoped variables (e.g. from disk on connect).
    public func loadVariables(_ all: [String: [String: String]]) async {
        await runtime.loadVariables(all)
    }

    /// A snapshot of every scope's variables (for persistence).
    public func variablesSnapshot() async -> [String: [String: String]] {
        await runtime.variablesSnapshot()
    }

    /// Set the scope `getVar`/`setVar`/`deleteVar` operate on.
    public func setVariableScope(_ scope: String) async {
        await runtime.setVariableScope(scope)
    }

    /// Set the ambient context `proteles.info`/`proteles.pluginID` report.
    public func setPluginContext(_ context: PluginContext) async {
        await runtime.setPluginContext(context)
    }

    /// Update the live connection state reported by `proteles.isConnected`.
    public func setConnected(_ value: Bool) async {
        await runtime.setConnected(value)
    }

    /// Push the user's configured output font name, reported by
    /// `GetAlphaOption("output_font_name")`.
    public func setOutputFontName(_ name: String) async {
        await runtime.setOutputFontName(name)
    }

    /// Install the MUSHclient compatibility globals (`Send`, `Note`,
    /// `ColourNote`, `GetVariable`, `GetInfo`, …) on top of `proteles.*`.
    public func loadCompatShim() async throws {
        try await runtime.loadCompatShim()
    }

    /// The scopes whose variables changed since the last call (clears the
    /// set), so the host persists only what changed.
    public func takeDirtyVariableScopes() async -> Set<String> {
        await runtime.takeDirtyVariableScopes()
    }

    /// Run an arbitrary script (e.g. from an alias or a command), returning
    /// its effects. Errors surface as a red note.
    @discardableResult
    public func run(_ script: String) async -> [ScriptEffect] {
        await runScript(script, matches: [], named: [:])
    }

    // MARK: - Private

    /// Run a user/plugin script chunk with the firing captures. Internal (not
    /// private) so ``runOwnedScript`` in the automation extension can reach it.
    func runScript(
        _ script: String,
        matches: [String],
        named: [String: String],
        styles: [ScriptStyleRun] = []
    ) async -> [ScriptEffect] {
        do {
            return try await runtime.runScript(script, matches: matches, named: named, styles: styles)
        } catch {
            let message = "Script error: \(error)"
            let diagnostic = ScriptEffect.diagnostic(source: "user", message: message)
            guard runtime.errorNotesVisible else { return [diagnostic] }
            return [.note(text: message, foreground: "red", background: nil), diagnostic]
        }
    }
}
