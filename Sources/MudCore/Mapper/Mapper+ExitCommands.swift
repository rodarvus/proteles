import Foundation

/// The `mapper` portal / custom-exit / findpath / purge command surface,
/// split from Mapper+Commands.swift to keep each file within the length
/// budget. Mirrors `aard_GMCP_mapper`'s command names + DB format for
/// compatibility (verified vs the live Aardwolf.db); implementation is our own.
extension Mapper {
    /// Portals / custom-exit / findpath / purge subcommands, split from
    /// ``handleSecondaryCommand`` to keep each within the complexity budget.
    func handleMapManagementCommand(_ sub: String, _ arg: String) -> [ScriptEffect] {
        switch sub {
        case "portals": listPortals(arg)
        case "portal": addPortalCommand(arg)
        case "fullportal": fullPortalCommand(arg)
        case "cexits": listCustomExits(arg)
        case "cexit": customExitCommand(arg)
        case "fullcexit": fullCustomExitCommand(arg)
        case "cexit_wait": cexitWaitCommand(arg)
        default: handleMaintenanceCommand(sub, arg)
        }
    }

    /// Purge / delete / cache subcommands, split out to keep the dispatch
    /// within the cyclomatic-complexity budget.
    private func handleMaintenanceCommand(_ sub: String, _ arg: String) -> [ScriptEffect] {
        switch sub {
        case "purgeroom": purgeRoomCommand()
        case "purgezone": purgeZoneCommand(arg)
        case "clearcache": clearCacheCommand()
        case "delete": deleteCommand(arg)
        case "purge": purgeCommand(arg)
        default: handlePortalEditCommand(sub, arg)
        }
    }

    /// Portal-edit + exit-lock subcommands (change/recall/level/lockexit),
    /// split out for the complexity budget.
    private func handlePortalEditCommand(_ sub: String, _ arg: String) -> [ScriptEffect] {
        switch sub {
        case "change": changePortalCommand(arg)
        case "portalrecall": portalRecallCommand(arg)
        case "portallevel": portalLevelCommand(arg)
        case "bounceportal": bouncePortalCommand(arg)
        case "bouncerecall": bounceRecallCommand(arg)
        case "lockexit": lockExitCommand(arg)
        default: handleRoomFlagCommand(sub, arg)
        }
    }

    /// Room-flag + maintenance subcommands (reset/backup/noportal/norecall/
    /// ignore mismatch), split out for the complexity budget.
    private func handleRoomFlagCommand(_ sub: String, _ arg: String) -> [ScriptEffect] {
        switch sub {
        case "reset", "resetaard": resetCommand()
        case "backup": backupCommand()
        case "noportal": noportalCommand(arg)
        case "norecall": norecallCommand(arg)
        case "ignore": ignoreMismatchCommand(arg)
        default: [Self.note("Unknown mapper command '\(sub)'. Try 'mapper help'.")]
        }
    }

    /// `mapper reset` / `resetaard` (reference `reset_aard`): forget the current
    /// room and re-request it. The reference re-initialises silently, so we emit
    /// no note — just the GMCP room request.
    private func resetCommand() -> [ScriptEffect] {
        clearCurrentRoom()
        return [.sendGMCP("request room")]
    }

    /// `mapper backup` (reference `manual_backup`) — archive the map database
    /// into a `db_backups/` directory beside it, keeping the most recent few.
    private func backupCommand() -> [ScriptEffect] {
        let stamp = Self.backupTimestamp.string(from: Date())
        let dir = store.url.deletingLastPathComponent()
            .appendingPathComponent("db_backups", isDirectory: true)
        let base = store.url.deletingPathExtension().lastPathComponent
        let dest = dir.appendingPathComponent("\(base).\(stamp).db")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: store.url, to: dest)
            Self.pruneBackups(in: dir, base: base, keep: Self.backupsToKeep)
            return [Self.note("Map backed up to db_backups/\(dest.lastPathComponent).")]
        } catch {
            return [Self.note("Backup failed.")]
        }
    }

    /// How many timestamped map backups to keep in `db_backups/`.
    private static let backupsToKeep = 10

    /// Keep the newest `keep` backups for `base`, deleting older ones — the
    /// `yyyyMMdd-HHmmss` stamp in the filename sorts chronologically.
    private static func pruneBackups(in dir: URL, base: String, keep: Int) {
        let manager = FileManager.default
        guard let files = try? manager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        let backups = files
            .filter { $0.lastPathComponent.hasPrefix("\(base).") && $0.pathExtension == "db" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let excess = backups.count - keep
        guard excess > 0 else { return }
        for url in backups.prefix(excess) {
            try? manager.removeItem(at: url)
        }
    }

    private static let backupTimestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    /// `mapper lockexit <dir> <level>` — set the level lock on the current
    /// room's exit. (The reference uses a listbox; we take the dir explicitly.)
    private func lockExitCommand(_ arg: String) -> [ScriptEffect] {
        guard let uid = currentRoomUID else { return [Self.note("Your current location is unknown.")] }
        let tokens = arg.split(separator: " ").map(String.init)
        guard tokens.count >= 2, let level = Int(tokens[1]) else {
            return [Self.note("Usage: mapper lockexit <direction> <level>")]
        }
        // The user may type a full word ("north"); exits are keyed by GMCP's
        // abbreviation ("n"), so normalize before the lookup (custom exits like
        // "yiff" pass through unchanged).
        let typed = tokens[0]
        let dir = RichExits.canonicalDirection(typed)
        let changed = (try? store.setExitLevel(from: uid, dir: dir, level: level)) ?? false
        if changed { reloadGraphAndPublish() }
        return [Self.note(changed
                ? "Exit '\(typed)' from room \(uid) locked to level \(max(0, level))."
                : "No '\(typed)' exit from here.")]
    }

    // MARK: - Custom exits (cexits)

    /// The current room's custom (non-cardinal) exits, read from the in-memory
    /// graph — the data source for the Rich Exits feature's clickable custom
    /// tokens. Cardinal exits come from GMCP `room.info`, so they're excluded
    /// here. Sorted by command for a stable display order. Empty when the
    /// current room is unknown or has no custom exits.
    public func currentRoomCustomExits() -> [RichExits.CustomExit] {
        guard let uid = currentRoomUID, let room = graph.rooms[uid] else { return [] }
        return room.exits.values
            .filter { !RichExits.isCardinalDirection($0.dir) }
            .map { exit in
                let name = graph.rooms[exit.to].map { AardwolfColor.stripped($0.name) } ?? ""
                return RichExits.CustomExit(
                    command: exit.dir, destination: exit.to, destinationName: name.isEmpty ? nil : name
                )
            }
            .sorted { $0.command < $1.command }
    }

    /// `mapper cexit <command>` (reference `custom_exit`): run the command and
    /// record the room you land in as the destination of a custom exit from the
    /// current room. The confirmation/failure lands after the cexit delay
    /// (``finalizeCexit``).
    private func customExitCommand(_ arg: String) -> [ScriptEffect] {
        let dir = arg.trimmingCharacters(in: .whitespaces)
        guard !dir.isEmpty else { return [Self.note("Usage: mapper cexit <direction command>")] }
        guard let from = currentRoomUID else { return [Self.note("Your current location is unknown.")] }
        guard from != "-1" else {
            return [Self.note("CEXIT FAILED: You cannot link custom exits from unmappable rooms.")]
        }
        let baseDelay = tempCexitDelay ?? Mapper.cexitDelaySeconds
        tempCexitDelay = nil
        // A cexit command may embed `wait(N)` pauses; the reference samples the
        // destination after `cexit_delay + added_waits` so the sample lands
        // after the paced walk completes (custom_exit). Add the summed waits.
        let addedWaits = WaitWalk.steps(from: dir).reduce(0.0) {
            if case .wait(let seconds) = $1 { return $0 + seconds }
            return $0
        }
        let delay = Double(baseDelay) + addedWaits
        let generation = beginPendingCexit(from: from, dir: dir)
        // Run-and-sample: send the command, then check the destination after
        // the cexit delay (the reference's wait.time + current_room sample).
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            await self?.finalizeCexit(generation: generation)
        }
        // A wait-bearing cexit is paced (ExecuteWithWaits) so `wait(N)` never
        // reaches the MUD; a plain one re-enters the pipeline so a stacked
        // `open south;s` splits into `open south` then `s`.
        let move: ScriptEffect = WaitWalk.containsWait(dir)
            ? .walkWithWaits(command: dir, emitEndRunning: false)
            : .execute(dir)
        return [
            move,
            Self.note("CEXIT: WAIT FOR CONFIRMATION BEFORE MOVING."),
            Self.note("This should take about \(Int(delay.rounded())) seconds.")
        ]
    }

    /// `mapper fullcexit {command} <from> <to> [level]` (reference
    /// `custom_fullexit`): add a custom exit with explicit endpoints. Both rooms
    /// must be known; the level lock is taken as an arg (the reference dialog).
    private func fullCustomExitCommand(_ arg: String) -> [ScriptEffect] {
        let groups = Self.braceGroups(arg)
        let trailing = arg.components(separatedBy: "}").last ?? ""
        let tokens = trailing.split(separator: " ").map(String.init)
        guard let dir = groups.first, !dir.isEmpty else { return [Self.note("Nothing to do!")] }
        guard let from = tokens.first else { return [Self.note("CEXIT FAILED: No start room provided.")] }
        guard graph.rooms[from] != nil else {
            return [Self.note("CEXIT FAILED: Room \(from) is unknown.")]
        }
        guard tokens.count >= 2 else { return [Self.note("CEXIT FAILED: No destination room provided.")] }
        let to = tokens[1]
        guard graph.rooms[to] != nil else {
            return [Self.note("CEXIT FAILED: Room \(to) is unknown.")]
        }
        guard to != from else {
            return [Self.note("CEXIT FAILED: Custom Exit \(dir) leads back here!")]
        }
        let level = tokens.count > 2 ? max(0, Int(tokens[2]) ?? 0) : 0
        let quiet = tokens.last == "quiet"
        do {
            try store.addCustomExit(dir: dir, from: from, to: to, level: level)
            reloadGraphAndPublish()
            if quiet { return [] }
            return [Self.note("Custom Exit CONFIRMED: \(from) (\(dir)) -> \(to) [lock level \(level)]")]
        } catch {
            return [Self.note("Couldn't store that custom exit.")]
        }
    }

    // MARK: - portal/findpath argument resolution

    /// Resolve a findpath/portal argument: an all-digit room id, or a unique
    /// room-name match.
    private func resolveUID(_ arg: String) -> String? {
        if looksLikeRoomID(arg) { return arg }
        if case .uid(let uid) = resolveRoom(arg) { return uid }
        return nil
    }

    // MARK: - Portals

    /// `mapper portal <use-command>` (reference alias `^mapper portal (.+)$` →
    /// `map_portal`): store a hand-held portal from *anywhere* to the **current**
    /// room, keyed by the entire rest of the line. The keyword may contain
    /// spaces and `;;`-stacked steps (`hold amulet;;enter`, or
    /// `dinv portal use 3786029567`) and is NOT split — the reference passes the
    /// whole `(.+)` capture through as `keyword`, with `destination` always the
    /// current room and the level prompted (we default it to 0 = no lock). To
    /// set an explicit destination/level *without standing there*, use the
    /// separate `mapper fullportal {<command>} {<destination>} <level>` form
    /// (``fullPortalCommand``); there is no space-separated destination/level on
    /// the plain `mapper portal` alias.
    private func addPortalCommand(_ arg: String) -> [ScriptEffect] {
        let keyword = arg.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else {
            return [Self.note("Usage: mapper portal <use-command>  (ex: 'mapper portal recall')")]
        }
        // `level: nil` → `storePortal` prompts for the level lock (reference
        // `map_portal`'s `utils.inputbox`); the destination is the current room.
        return storePortal(dir: keyword, touid: currentRoomUID, level: nil)
    }

    /// `mapper fullportal {use-command} {destination} <level>`.
    private func fullPortalCommand(_ arg: String) -> [ScriptEffect] {
        let groups = Self.braceGroups(arg)
        guard groups.count >= 2 else {
            return [Self.note("Usage: mapper fullportal {use-command} {destination-room} <level>")]
        }
        let trailing = arg.components(separatedBy: "}").last ?? ""
        let levelToken = trailing.trimmingCharacters(in: .whitespaces).split(separator: " ").first
        let level = Int(levelToken.map(String.init) ?? "") ?? 0
        return storePortal(dir: groups[0], touid: groups[1], level: level)
    }

    /// The shared `create_portal` body: validate the destination, resolve the
    /// level lock (explicit for `fullportal`, prompted for plain `portal`),
    /// auto-detect a recall portal (home/hom/recall), store it, and emit the
    /// reference's messages verbatim.
    ///
    /// `level == nil` means "prompt" (the plain `mapper portal <cmd>` path);
    /// `fullportal` passes the explicit level it parsed from the braces. The
    /// reference orders this as: validate room → prompt level → store, so an
    /// unknown room fails *before* we bother the user with a level dialog.
    private func storePortal(dir rawDir: String, touid: String?, level: Int?) -> [ScriptEffect] {
        let dir = rawDir.trimmingCharacters(in: .whitespaces)
        guard let destination = touid else {
            return [Self
                .note(
                    "PORTAL FAILED: No room received from the mud yet. Try using the 'LOOK' command first."
                )]
        }
        guard graph.rooms[destination] != nil else {
            return [Self.note("PORTAL [\(dir)] FAILED: Room \(destination) is unknown.")]
        }
        let resolvedLevel: Int
        if let level {
            resolvedLevel = level
        } else if let prompted = promptPortalLevel(toRoom: destination) {
            resolvedLevel = prompted
        } else {
            // Cancelled or invalid input (reference: `if not level then …`).
            return [Self.note("No level given. Portal creation cancelled.")]
        }
        let recall = ["home", "hom", "recall"].contains(dir.lowercased())
        var out: [ScriptEffect] = []
        if recall {
            out.append(Self.note(""))
            out.append(MapperOutput.colourLine(
                "PORTAL AUTO-DETECT: '\(dir)' was automatically recognized as a recall portal.",
                colour: MapperOutput.autoDetectColour
            ))
            out.append(MapperOutput.colourLine(
                "If this is incorrect, you can change it using 'mapper portalrecall <index>' "
                    + "(find the index with 'mapper portals').",
                colour: MapperOutput.autoDetectColour
            ))
            out.append(Self.note(""))
        }
        do {
            try store.addPortal(dir: dir, touid: destination, level: resolvedLevel, recall: recall)
            reloadGraphAndPublish()
            out.append(Self.note("Storing '\(dir)' as a portal to room \(destination)."))
            out.append(Self.note(""))
            out.append(Self.note("Portal given minimum level lock of \(resolvedLevel)."))
            out.append(Self.note(""))
            return out
        } catch {
            return [Self.note("Couldn't store that portal.")]
        }
    }

    /// Prompt for a portal's minimum level lock via the native input dialog —
    /// the reference `map_portal` pops `utils.inputbox` (default "0", validated
    /// as a non-negative integer; cancelling aborts creation). Returns the
    /// entered level, or `nil` when the user cancelled or typed an invalid value
    /// (mirroring the reference's `if not level then` abort). With no dialog
    /// provider (headless/tests) it returns 0 — no lock — so creation succeeds.
    private func promptPortalLevel(toRoom destination: String) -> Int? {
        guard let dialogProvider else { return 0 }
        let message = "Please enter the level of your portal to \(destination), "
            + "or leave at 0 to not add a level-lock"
        let result = dialogProvider(.input(
            prompt: message, title: "Portal Level", defaultText: "0", multiline: false
        ))
        guard case .text(let entered?) = result else { return nil } // Cancel → nil.
        guard let value = Int(entered.trimmingCharacters(in: .whitespaces)), value >= 0 else {
            return nil // Non-numeric/negative — reference re-validates in-dialog; we abort.
        }
        return value
    }

    // MARK: - delete / purge

    private func deleteCommand(_ arg: String) -> [ScriptEffect] {
        let tokens = arg.split(separator: " ", maxSplits: 1).map(String.init)
        switch tokens.first?.lowercased() {
        case "portal":
            return deletePortalEdit(tokens.count > 1 ? tokens[1] : "")
        case "note":
            return deleteNoteCommand()
        case "cexits":
            return deleteCustomExitsHere()
        case "exits":
            return deleteExitsCommand(tokens.count > 1 ? tokens[1] : "")
        default:
            return [Self.note(
                "Usage: mapper delete portal <cmd> | delete cexits | delete exits to|from <room>"
            )]
        }
    }

    /// `mapper delete exits to|from <room>` — remove the exits between the
    /// current room and another (reference: to → from current, from → into).
    private func deleteExitsCommand(_ arg: String) -> [ScriptEffect] {
        guard let here = currentRoomUID else { return [Self.note("Your current location is unknown.")] }
        let tokens = arg.split(separator: " ", maxSplits: 1).map(String.init)
        guard tokens.count == 2, let other = resolveUID(tokens[1]) else {
            return [Self.note("Usage: mapper delete exits to|from <room>")]
        }
        let count: Int
        switch tokens[0].lowercased() {
        case "to": count = (try? store.deleteExits(from: here, to: other)) ?? 0
        case "from": count = (try? store.deleteExits(from: other, to: here)) ?? 0
        default: return [Self.note("Usage: mapper delete exits to|from <room>")]
        }
        if count > 0 { reloadGraphAndPublish() }
        return [Self.note("Deleted \(count) exit(s).")]
    }

    private func purgeCommand(_ arg: String) -> [ScriptEffect] {
        let normalized = arg.lowercased().split(separator: " ").joined(separator: " ")
        switch normalized {
        case "portals":
            pendingConfirm = "purge portals"
            return [Self.note(
                "Are you sure you want to purge all portal exits? "
                    + "To confirm type 'mapper purge portals confirm'."
            )]
        case "portals confirm":
            guard pendingConfirm == "purge portals" else { return [confirmAborted()] }
            pendingConfirm = nil
            try? store.purgePortals()
            // map_portal_purge also clears the bounce designations.
            bouncePortalDir = nil
            bounceRecallDir = nil
            try? store.deleteStorage(Self.bouncePortalKey)
            try? store.deleteStorage(Self.bounceRecallKey)
            reloadGraphAndPublish()
            return [Self.note("Purged all mapper portals.")]
        case "cexits":
            pendingConfirm = "purge cexits"
            return [Self.note(
                "Are you sure you want to purge all custom mapper exits? "
                    + "To confirm type 'mapper purge cexits confirm'."
            )]
        case "cexits confirm":
            guard pendingConfirm == "purge cexits" else { return [confirmAborted()] }
            pendingConfirm = nil
            try? store.purgeCustomExits(area: nil)
            reloadGraphAndPublish()
            return [Self.note("Purged all custom exits.")]
        case "cexits area":
            pendingConfirm = "purge cexits area"
            return [Self.note(
                "Are you sure you want to purge all custom mapper exits in this area? "
                    + "To confirm type 'mapper purge cexits area confirm'."
            )]
        case "cexits area confirm":
            guard pendingConfirm == "purge cexits area" else { return [confirmAborted()] }
            pendingConfirm = nil
            let area = currentRoomUID.flatMap { graph.rooms[$0]?.area }
            try? store.purgeCustomExits(area: area)
            reloadGraphAndPublish()
            return [Self.note("Purged all area custom exits.")]
        default:
            return [Self.note("Usage: mapper purge portals | purge cexits [area]")]
        }
    }

    /// The reference's `confirm_catch` failure note for a `… confirm` that
    /// doesn't match the armed token.
    private func confirmAborted() -> ScriptEffect {
        Self.note("Failed to confirm '\(pendingConfirm ?? "")'. Aborting.")
    }

    private func purgeRoomCommand() -> [ScriptEffect] {
        guard let uid = currentRoomUID else { return [Self.note("Your current location is unknown.")] }
        try? store.purgeRoom(uid: uid)
        reloadGraphAndPublish()
        return [Self.note("Purged room \(uid) from the map.")]
    }

    /// `mapper purgezone <keyword>` (reference `map_purgezone`): delete a mapped
    /// area by its keyword (must be a known area uid), reporting the area's
    /// display name.
    private func purgeZoneCommand(_ arg: String) -> [ScriptEffect] {
        let keyword = arg.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty, let area = graph.areas[keyword] else {
            return [
                Self.note("Syntax: mapper purgezone <keyword>"),
                Self.note("Try 'mapper areas' for a list of area keywords."),
                Self.note("")
            ]
        }
        try? store.purgeZone(area: keyword)
        reloadGraphAndPublish()
        return [Self.note("Purged \(area.name ?? keyword) from the mapper database.")]
    }

    /// `mapper clearcache` (reference `map_clearcache`): drop the in-memory room
    /// cache (we reload it from the database).
    private func clearCacheCommand() -> [ScriptEffect] {
        reloadGraphAndPublish()
        return [Self.note("Cleared local room cache.")]
    }

    /// Reload the in-memory graph from the store and republish — after a
    /// portal/purge edit so pathfinding + the panel reflect it.
    func reloadGraphAndPublish() {
        graph = (try? store.loadGraph()) ?? graph
        publishLayout()
    }

    /// Extract `{…}` groups from a command argument (fullportal/fullcexit).
    static func braceGroups(_ string: String) -> [String] {
        var groups: [String] = []
        var current = ""
        var inBrace = false
        for character in string {
            if character == "{" {
                inBrace = true
                current = ""
            } else if character == "}" {
                inBrace = false
                groups.append(current)
            } else if inBrace {
                current.append(character)
            }
        }
        return groups
    }
}
