import Foundation
import Logging

/// Runs the vendored Search-and-Destroy *logic* on a dedicated, sandboxed
/// ``LuaRuntime`` with a **curated** host binding — exactly the MUSHclient
/// functions S&D needs, backed by our `proteles.*` primitives (not the
/// generic `mush.lua` shim). The MUSHclient miniwindow (`Window*`/`Hyperlink`/
/// `movewindow`) is stubbed here and replaced by a native SwiftUI panel in
/// later stages; the search/campaign/gquest/DB logic is reused unchanged.
///
/// S1.2 scope: stand up the runtime, register S&D's modules, install the
/// bindings, and load `core.lua` (its functions become callable). Wiring the
/// triggers/aliases/timers + the data bridge + UI come in S1.3+.
public actor SearchAndDestroyHost {
    public enum HostError: Error, Equatable {
        case assetsMissing
        case loadFailed(String)
    }

    /// Internal (not private) so the shim-state mirror extension
    /// (`SearchAndDestroyHost+ShimState`) can evaluate the read accessors.
    let runtime: LuaRuntime
    /// The latest JSON model S&D published (via the `xg_draw_window` bridge).
    public private(set) var model: String?
    /// The last shim-readable state snapshot (the mirror's raw separator-
    /// joined form), so ``appendingShimState(to:)`` only emits a
    /// `.searchAndDestroyState` effect when the state actually changed.
    var lastShimStateSnapshot: String?

    /// S&D's triggers/aliases/timers, parsed from the vendored plugin XML.
    /// These drive the host's own matching (S&D runs on its dedicated runtime,
    /// not the shared `ScriptEngine`), populated by ``load()``.
    public private(set) var automations: MUSHclientPlugin?

    // S&D's own automation engines (pure value types). S&D runs on a dedicated
    // runtime with curated bindings, so it can't share `ScriptEngine`'s engines
    // — the host drives matching itself and runs fired scripts on `runtime`.
    var triggers = TriggerEngine()
    private var aliases = AliasEngine()
    private var timers = TimerEngine()
    /// Name → engine id, so S&D's `EnableTrigger`/`EnableTimer` (by name) can
    /// toggle the right rule.
    var triggerIDsByName: [String: UUID] = [:]
    private var timerIDsByName: [String: UUID] = [:]
    private var aliasIDsByName: [String: UUID] = [:]
    /// Set when a `DoAfter`/`DoAfterSpecial` one-shot is scheduled, so the
    /// session knows to re-arm its timer loop. Cleared by ``takeDidScheduleTimer``.
    private var didScheduleTimer = false

    /// Palette used to resolve a matched line's ANSI colours into the
    /// MUSHclient-style `styles` ints S&D's scan/consider re-render needs.
    /// Defaults to xterm (matching ``SessionLogger``); the app sets it from the
    /// active theme so scan/con colours match the surrounding output.
    private var renderPalette: ColorPalette = .xtermDefault

    public init() throws {
        runtime = try LuaRuntime()
    }

    /// Point S&D at its data directory — `GetInfo(66)` (where it finds the
    /// mapper DB as `<WorldName>.db` and keeps its own `SnDdb.db`) and the
    /// lsqlite3 sandbox root. Call before ``load()`` because S&D initializes
    /// path globals from `GetInfo(66)` at load time.
    public func configure(directory: String) async {
        let suffixed = directory.hasSuffix("/") ? directory : directory + "/"
        var context = PluginContext.default
        context.pluginID = Self.pluginID
        context.pluginName = "Search_and_Destroy"
        context.appDirectory = suffixed // GetInfo(66)
        context.worldDirectory = suffixed
        context.pluginDirectory = suffixed // GetInfo(60)
        await runtime.setPluginContext(context)
        await runtime.setSQLiteDirectory(directory)
    }

    /// Point S&D's direct mapper-DB reads at the per-character overlay (D-111):
    /// when it `sqlite3.open`s the shared `Aardwolf.db`, the overlay is ATTACHed
    /// and merged views are created so its unmodified SQL sees the character's
    /// portals/custom-exits/locks and notes. Safe before or after ``load()``;
    /// it applies to future `sqlite3.open` calls. Pass `nil`/`nil` for
    /// single-file (un-migrated) behaviour.
    public func configureMapperOverlay(sharedDBPath: String?, overlayPath: String?) async {
        await runtime.setMapperOverlay(sharedDBPath: sharedDBPath, overlayPath: overlayPath)
    }

    /// S&D's well-known MUSHclient plugin id.
    public static let pluginID = "30000000537461726C696E67"

    /// Register S&D's modules + curated bindings and load its `core.lua`.
    /// Throws if the vendored script is missing or fails to compile/run.
    public func load() async throws {
        // The dedicated runtime is ALL S&D: pin the variable scope so the
        // script's TOP-LEVEL GetVariable reads (the xset flags hydrate into
        // locals right here at load) and every write land in the persisted
        // S&D scope — not the default user scope (#52). Firings re-bind the
        // same scope per-run.
        await runtime.setVariableScope(Self.pluginID)

        // Automations first — their source (the plugin XML) is also the
        // preferred source for the SCRIPT, below.
        try loadAutomations()

        // Single source of truth (#53): run the `<script>` CDATA from the
        // same `Search_and_Destroy.xml` the triggers/aliases come from, so
        // functions and automations can never skew (the packaged release
        // shipped a current XML beside a stale pre-split `core.lua`, which
        // armed `xset autonav` with no `xset_autonav` to call). The split
        // `core.lua` remains the fallback for older installs.
        let raw: String
        if let script = automations?.script, !script.isEmpty {
            raw = script
        } else if let core = SearchAndDestroyAssets.core {
            raw = core
        } else {
            throw HostError.assetsMissing
        }
        // The [Proteles bridge] (model publishing for the native panel) is
        // injected HERE, not baked at packaging — so it rides on whatever
        // S&D source is installed. See SearchAndDestroyHost+BridgeInjection.
        // The shim accessors (`targets_as_json`/`goto_list_count`) append the
        // same way — see SearchAndDestroyHost+ShimState.
        let source = Self.appendingShimAccessors(to: Self.injectingBridge(into: raw))
        if !source.contains("[Proteles bridge]") {
            // The anchor (`function xg_draw_window()`) vanished from this
            // S&D source: the plugin still runs, but the native panel will
            // sit empty with no other hint — say so loudly in the log
            // (2026-06 audit: this failure was fully silent).
            Logger(label: "\(MudCore.loggerLabel).snd")
                .warning("S&D bridge anchor not found; the native panel will not update")
        }

        // S&D's `require`/`dofile` targets resolve from these modules (the
        // loader falls back to a module by basename for dofile): its own data
        // modules (downloaded with it) + Gammon's bundled wait/check.
        await runtime.registerModules(SearchAndDestroyAssets.helperModules) // constants, area data
        await runtime.registerModules(MUSHHelperAssets.modules) // wait, check (Gammon)
        await runtime.registerModules(LuaRuntime.standardHelpers.filter {
            ["serialize", "tprint", "json", "aardwolf_colors"].contains($0.key)
        })
        await runtime.registerModule("movewindow", source: Self.movewindowStub)

        // Curated host API (globals S&D calls), then the script itself; we
        // capture the bridge's published JSON in `run`.
        do {
            _ = try await runtime.run(Self.bindings)
            try await seedTriggerMetadata()
            _ = try await runtime.run(source)
            _ = try await runtime.run(Self.postLoadOverrides)
        } catch {
            throw HostError.loadFailed(String(describing: error))
        }
    }

    /// Neutralise S&D's network self-update path. `download_file` checks an
    /// `async` HTTP helper we don't provide and otherwise emits a visible
    /// "Error on file download" note on startup (via `check_for_updates`).
    /// Override it (and the update entry points) to quiet no-ops — Proteles
    /// vendors S&D; it isn't self-updating.
    private static let postLoadOverrides = """
    if type(download_file) == "function" then download_file = function() end end
    if type(check_for_updates) == "function" then check_for_updates = function() end end
    if type(force_update_check) == "function" then force_update_check = function() end end
    -- download_sounds gates `xset sound` turning ON: the original HTTP-fetches
    -- its two wavs if missing, then reports via callback. Our cues are local
    -- (the user's Sounds/ or the bundled set), so report success — the
    -- first-cut no-op never invoked the callback, which made `xset sound`
    -- silently impossible to enable (2026-06-11 live test).
    if type(download_sounds) == "function" then
      download_sounds = function(callback) if callback then callback(true) end end
    end

    -- Auto-detect an already-running campaign. `setup_scan_con_triggers()` runs
    -- exactly once, when init finishes (`init_called == 2`), so wrapping it is a
    -- reliable "init complete" signal — and unlike `init_called`/
    -- `current_activity` (core.lua locals invisible to this chunk) it's a global
    -- we can hook. We persistently arm `trg_cp_info_targets`/`trg_cp_info_level_taken`
    -- here (in a consumed timer-fire path, so the enable reaches the host engine).
    -- Two cases need the entry trigger armed:
    --   • Aardwolf auto-shows "YOUR CURRENT CAMPAIGN" on login, often *before* any
    --     `cp info` — unarmed, that block scrolls by unparsed and detection misses.
    --   • S&D's own init (core.lua) always probes `cp info` once on connect —
    --     `do_cp_info()` if the area range is cached, else via `area_index_end`'s
    --     raw `cp info` (which does NOT arm the scrape triggers itself). Arming
    --     here covers the raw-`cp info` branch so the result is parsed.
    -- We do NOT send our own `cp info`: S&D already sends exactly one on connect,
    -- so a second send here just double-printed the campaign block (the scrape
    -- triggers aren't gagged — matching MUSHclient, which shows it once).
    if type(setup_scan_con_triggers) == "function" then
      local __snd_orig_setup = setup_scan_con_triggers
      setup_scan_con_triggers = function(...)
        __snd_orig_setup(...)
        EnableTrigger("trg_cp_info_level_taken", true)
        EnableTrigger("trg_cp_info_targets", true)
      end
    end
    """

    /// Call an S&D global function by name with string arguments — the
    /// `CallPlugin(<S&D id>, fn, …)` bridge for shim plugins (the user
    /// plugin's campaign mode drives `do_cp_check` etc.). The name must be a
    /// plain identifier; unknown functions are a quiet no-op (matching
    /// MUSHclient's eNoSuchRoutine tolerance).
    public func call(_ function: String, args: [String] = []) async -> [ScriptEffect] {
        let identifier = function.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
        guard identifier, !function.isEmpty else { return [] }
        let quoted = args.map { arg in
            "\"" + arg
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                + "\""
        }.joined(separator: ", ")
        let effects = await (try? runtime.run(
            "if type(\(function)) == 'function' then \(function)(\(quoted)) end"
        )) ?? []
        return await appendingShimState(to: consume(effects))
    }

    /// Force a campaign/quest detection pass — run S&D's `do_cp_info()` (sends
    /// `cp info`, enables the scrape triggers, and on the end-of-info line sets
    /// `current_activity = "cp"` + publishes). Used by the panel's "Scan now"
    /// and a best-effort auto-scan after connect, so an *already-running*
    /// campaign is detected without the player re-requesting it (S&D otherwise
    /// only auto-detects on the grant line or from cached area data).
    public func scanForActivity() async -> [ScriptEffect] {
        let effects = await (try? runtime.run(
            "if type(do_cp_info) == 'function' then do_cp_info() end"
        )) ?? []
        return await appendingShimState(to: consume(effects))
    }

    /// Parse S&D's triggers/aliases/timers from the vendored plugin XML into
    /// ``automations``. The XML carries PCRE regexes with `(?<name>…)` groups
    /// that aren't valid XML attribute content, so it's normalised first
    /// (``SearchAndDestroyXML``) before the shared ``MUSHclientPluginLoader``
    /// reads it. Idempotent; also runs as part of ``load()``.
    public func loadAutomations() throws {
        guard let xml = SearchAndDestroyAssets.pluginXML else { throw HostError.assetsMissing }
        let plugin: MUSHclientPlugin
        do {
            plugin = try MUSHclientPluginLoader.parse(xml: SearchAndDestroyXML.normalise(xml))
        } catch {
            throw HostError.loadFailed(String(describing: error))
        }
        automations = plugin
        seedEngines(from: plugin)
    }

    /// Load S&D's automations into the host's engines. Patterns that don't
    /// compile (a PCRE construct ICU rejects) are skipped, best-effort, so one
    /// odd trigger can't disable the whole plugin.
    private func seedEngines(from plugin: MUSHclientPlugin) {
        triggers = TriggerEngine()
        aliases = AliasEngine()
        timers = TimerEngine()
        triggerIDsByName.removeAll()
        timerIDsByName.removeAll()
        aliasIDsByName.removeAll()

        for trigger in plugin.triggers {
            guard (try? triggers.add(trigger)) != nil else { continue }
            if let name = trigger.name { triggerIDsByName[name] = trigger.id }
        }
        for alias in plugin.aliases {
            guard (try? aliases.add(alias)) != nil else { continue }
            if let name = alias.name { aliasIDsByName[name] = alias.id }
        }
        for timer in plugin.timers {
            guard let id = try? timers.add(timer) else { continue }
            if let name = timer.label { timerIDsByName[name] = id }
        }
    }

    // MARK: - Dispatch (the session drives these)

    /// Run an incoming MUD line through S&D's triggers, returning the outward
    /// effects (sends/echoes/published model) and whether any matched trigger
    /// gags the line (`omit_from_output` — S&D's cp info/check scrape triggers
    /// all set it, so its internal command output never reaches the window).
    /// Enable/disable effects S&D's Lua emitted are applied to the host's own
    /// engines, not returned.
    public func process(
        _ line: String,
        runs: [StyledRun] = []
    ) async -> (effects: [ScriptEffect], gag: Bool) {
        let styles = Self.styleRuns(text: line, runs: runs, palette: renderPalette)
        var out: [ScriptEffect] = []
        var gag = false
        var fired = false
        for firing in triggers.process(line) {
            fired = true
            if firing.gag { gag = true }
            out += await applyFiring(
                send: firing.send,
                script: firing.script,
                match: firing.match,
                styles: styles
            )
        }
        // Only firings can move S&D's state — skip the mirror probe on the
        // (overwhelmingly common) lines that match nothing.
        if fired { out = await appendingShimState(to: out) }
        return (out, gag)
    }

    /// Set the palette S&D uses to resolve a matched line's ANSI colours for the
    /// scan/consider re-render (so they match the user's active theme). Call
    /// when the theme changes; defaults to xterm.
    public func setRenderPalette(_ palette: ColorPalette) {
        renderPalette = palette
    }

    /// Convert a matched line's styled runs into MUSHclient-style `styles` runs
    /// (resolving each run's ANSI fore/back to a BGR-packed int via `palette`),
    /// so S&D's scan/consider handlers re-render the line in colour.
    static func styleRuns(text: String, runs: [StyledRun], palette: ColorPalette) -> [ScriptStyleRun] {
        guard !runs.isEmpty else { return [] }
        let nsText = text as NSString
        return runs.compactMap { run in
            let lower = run.utf16Range.lowerBound
            let length = run.utf16Range.count
            guard lower >= 0, lower + length <= nsText.length else { return nil }
            return ScriptStyleRun(
                text: nsText.substring(with: NSRange(location: lower, length: length)),
                textColour: bgrInt(palette.resolveForeground(run.style.foreground, bold: run.style.bold)),
                backColour: bgrInt(palette.resolveBackground(run.style.background))
            )
        }
    }

    /// Pack an `RGB` into the BGR int MUSHclient's `RGBColourToName` decodes
    /// (red in the low byte, then green, then blue).
    private static func bgrInt(_ rgb: RGB) -> Int {
        Int(rgb.red) | (Int(rgb.green) << 8) | (Int(rgb.blue) << 16)
    }

    /// Offer a typed command to S&D's aliases. Returns the resulting effects,
    /// or `nil` if no S&D alias matched (so the caller sends it normally).
    public func expandCommand(_ input: String) async -> [ScriptEffect]? {
        let firings = aliases.match(input)
        guard !firings.isEmpty else { return nil }
        var out: [ScriptEffect] = []
        for firing in firings {
            guard let send = firing.send else { continue }
            switch firing.target {
            case .script:
                await out += consume(runScript(send, match: firing.match))
            case .world: out.append(.send(send))
            case .execute: out.append(.execute(send))
            case .output: out.append(.echo(send))
            }
        }
        return await appendingShimState(to: out)
    }

    /// The next instant any enabled S&D timer is due, or nil if none — so the
    /// session's timer loop can include S&D's deadlines.
    public func nextTimerDeadline() -> Date? {
        timers.nextDeadline()
    }

    /// Fire any of S&D's timers that are due at `now` (e.g. the one-shot
    /// `tim_init_plugin` bootstrap and the navigation tick timers).
    public func fireTimers(at now: Date = Date()) async -> [ScriptEffect] {
        var out: [ScriptEffect] = []
        var fired = false
        for firing in timers.due(at: now) {
            fired = true
            out += await applyFiring(send: firing.send, script: firing.script, match: nil)
        }
        if fired { out = await appendingShimState(to: out) }
        return out
    }

    /// S&D's GMCP-handler plugin id (`plugin_id_gmcp_handler` in core.lua).
    /// Its `gmcp(path)`/`send_gmcp_packet` route `CallPlugin` to this id; our
    /// curated bindings answer it from the runtime's live `proteles.gmcp`.
    public static let gmcpHandlerID = "3e7dedbe37e44942dd46d264"

    /// Update S&D's view of the connection (`IsConnected()` gates its
    /// init/bootstrap). Mirror the session's connection state here.
    public func setConnected(_ value: Bool) async {
        await runtime.setConnected(value)
    }

    /// Project a GMCP message into S&D's runtime (`proteles.gmcp`) and fire its
    /// `OnPluginBroadcast(1, <gmcp id>, "GMCP", package)` — the path by which
    /// S&D learns it's on a campaign/quest and tracks the current room.
    public func applyGMCP(package: String, json: String) async -> [ScriptEffect] {
        var effects = await runtime.applyGMCP(package: package, json: json)
        effects += await runtime.callGlobal("OnPluginBroadcast", [
            .number(1),
            .string(Self.gmcpHandlerID),
            .string("GMCP"),
            .string(package)
        ])
        return await appendingShimState(to: consume(effects))
    }

    private func applyFiring(
        send: String?,
        script: String?,
        match: TriggerMatch?,
        styles: [ScriptStyleRun] = []
    ) async -> [ScriptEffect] {
        var out: [ScriptEffect] = []
        if let send, !send.isEmpty { out.append(.send(send)) }
        if let script, !script.isEmpty {
            await out += consume(runScript(script, match: match, styles: styles))
        }
        return out
    }

    private func runScript(
        _ script: String,
        match: TriggerMatch?,
        styles: [ScriptStyleRun] = []
    ) async -> [ScriptEffect] {
        do {
            // Bound to S&D's registered context (D-108): the generic
            // `runScript` resets the ambient context, which blanked
            // `GetInfo(66)` inside firings — every fire-time `sqlite3.open`
            // built a relative path the sandbox denied, `area_index_line`
            // died silently per row, the area index stayed empty, and every
            // room-campaign target printed `unknown:` (see the runtime's
            // `runScript(_:asPlugin:)` doc).
            return try await runtime.runScript(
                script,
                asPlugin: Self.pluginID,
                matches: match?.captures ?? [],
                named: match?.named ?? [:],
                styles: styles
            )
        } catch {
            // Surface the failure instead of vanishing it — the dead trigger
            // handler above was invisible for weeks because this returned [].
            return [.note(
                text: "S&D script error: \(error)",
                foreground: "red",
                background: nil
            )]
        }
    }

    /// Apply S&D's host-internal enable/disable effects to the host's engines
    /// and capture the latest published model; return the remaining outward
    /// effects (sends/echoes/the model) for the session to apply. Its own
    /// publish leaves as ``ScriptEffect/searchAndDestroyModel(_:)`` (S0b
    /// item 6), so the session knows it is S&D's.
    private func consume(_ effects: [ScriptEffect]) -> [ScriptEffect] {
        var out: [ScriptEffect] = []
        for effect in effects {
            if case .publishModel(let json) = effect {
                model = json
                out.append(.searchAndDestroyModel(json))
            } else if !applyHostInternalEffect(effect) {
                out.append(effect)
            }
        }
        return out
    }

    /// Apply a host-internal automation effect (enable/timer/dynamic-trigger)
    /// to the host's own engines. Returns `true` if it was consumed, `false`
    /// if it's an outward effect the session should apply.
    private func applyHostInternalEffect(_ effect: ScriptEffect) -> Bool {
        switch effect {
        case .enableTrigger, .enableTimer, .enableAlias, .enableGroup:
            applyEnableEffect(effect)
        case .scheduleAfter(let seconds, let isScript, let body):
            scheduleOneShot(after: seconds, isScript: isScript, body: body)
        case .addTrigger(let name, let pattern, let flags, let script, let sequence):
            addDynamicTrigger(name: name, pattern: pattern, flags: flags, script: script, sequence: sequence)
        case .setTriggerGroup(let name, let group):
            setDynamicTriggerGroup(name: name, group: group)
        case .setTriggerOption(let name, let option, let value):
            setTriggerOptionByName(name: name, option: option, value: value)
        default:
            return false
        }
        return true
    }

    /// Apply a name-based enable/disable to the matching engine.
    private func applyEnableEffect(_ effect: ScriptEffect) {
        switch effect {
        case .enableTrigger(let name, let on):
            if let id = triggerIDsByName[name] { triggers.setEnabled(on, id: id) }
        case .enableTimer(let name, let on):
            if let id = timerIDsByName[name] { timers.setEnabled(on, id: id) }
        case .enableAlias(let name, let on):
            if let id = aliasIDsByName[name] { aliases.setEnabled(on, id: id) }
        case .enableGroup(let name, let on):
            triggers.setGroupEnabled(on, group: name)
            timers.setGroupEnabled(on, group: name)
        default:
            break
        }
    }

    /// MUSHclient AddTrigger flag bits (submodules/mushclient/flags.h).
    private enum TriggerFlag {
        static let enabled = 0x01
        static let omitFromOutput = 0x04
        static let ignoreCase = 0x10
        static let regularExpression = 0x20
    }

    /// Register a trigger at runtime into the host's TriggerEngine (S&D's
    /// scan/consider matchers via `AddTriggerEx`). The script name becomes the
    /// MUSHclient-style call `fn(name, matches[0], matches, styles or {})`.
    /// MUSHclient passes a 4th `styles` array (the matched line's colour runs);
    /// S&D's `consider_trigger`/`scan_mob` iterate it to re-render the line, so
    /// the runtime sets the `styles` global per fire (`or {}` guards the no-line
    /// paths). Omitting it crashed `ipairs(nil)` and killed scan/consider output.
    private func addDynamicTrigger(name: String, pattern: String, flags: Int, script: String, sequence: Int) {
        let isRegex = flags & TriggerFlag.regularExpression != 0
        let call = script.isEmpty ? nil
            : "\(script)(\(Self.luaString(name)), matches[0], matches, styles or {})"
        let trigger = Trigger(
            name: name,
            pattern: isRegex ? .regex(pattern) : .wildcard(pattern),
            caseSensitive: flags & TriggerFlag.ignoreCase == 0,
            enabled: flags & TriggerFlag.enabled != 0,
            sequence: sequence,
            gag: flags & TriggerFlag.omitFromOutput != 0,
            script: call
        )
        if let existing = triggerIDsByName[name] { triggers.remove(id: existing) }
        guard (try? triggers.add(trigger)) != nil else { return }
        triggerIDsByName[name] = trigger.id
    }

    /// Set a runtime trigger's group (so `EnableTriggerGroup` toggles it).
    private func setDynamicTriggerGroup(name: String, group: String) {
        guard let id = triggerIDsByName[name],
              var trigger = triggers.allTriggers.first(where: { $0.id == id })
        else { return }
        trigger.group = group
        triggers.remove(id: id)
        if (try? triggers.add(trigger)) != nil { triggerIDsByName[name] = trigger.id }
    }

    /// A Lua string literal (escaped) for embedding a trigger name in a call.
    private static func luaString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// Add a one-shot timer (MUSHclient `DoAfter`/`DoAfterSpecial`) to S&D's
    /// own timer engine, and flag that the session should re-arm its timer
    /// loop (the loop exits when no timers remain, so a deferral scheduled
    /// while it's idle would otherwise never fire).
    private func scheduleOneShot(after seconds: Double, isScript: Bool, body: String) {
        let timer = MudTimer(
            schedule: .after(max(0, seconds)),
            action: isScript ? .script(body) : .send(body),
            temporary: true
        )
        guard (try? timers.add(timer)) != nil else { return }
        didScheduleTimer = true
    }

    /// Whether a deferred action was scheduled since the last check (read +
    /// cleared by the session so it can restart the timer loop just once).
    public func takeDidScheduleTimer() -> Bool {
        defer { didScheduleTimer = false }
        return didScheduleTimer
    }

    /// Whether a global Lua function of `name` is defined (for tests / sanity).
    public func functionExists(_ name: String) async -> Bool {
        await (try? runtime.string("type(\(name))")) == "function"
    }

    /// Run a Lua chunk in S&D's runtime, returning the effects its output
    /// calls produced (Note/ColourNote/Hyperlink/Send/…). Host-internal effects
    /// (enable/timer/addTrigger/publish) are applied via ``consume`` so the
    /// engine state mirrors a real firing; the raw effects are still returned.
    @discardableResult
    public func run(_ script: String) async throws -> [ScriptEffect] {
        let effects = try await runtime.run(script)
        _ = consume(effects)
        return await appendingShimState(to: effects)
    }

    /// Evaluate a Lua expression to a string (`tostring`), or nil on error.
    public func evaluate(_ expression: String) async -> String? {
        try? await runtime.string(expression)
    }
}
