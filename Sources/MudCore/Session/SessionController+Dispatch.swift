import Foundation

/// Typed-command dispatch: the in-app pipeline that runs before anything
/// reaches the wire (command stacking, `/lua`, native `mapper`, S&D's
/// aliases, then user aliases). Split from `SessionController.swift` for the
/// file-length budget.
extension SessionController {
    /// Route a command through the in-app pipeline (native `mapper …` → S&D →
    /// user aliases → MUD), without the user-input echo. Used by typed input and
    /// by a plugin's `Execute` (re-parsed as if typed, so S&D's
    /// `Execute("mapper goto …")` reaches the native mapper).
    func dispatchCommand(_ command: String) async throws {
        // Note/description editor mode (suspended automations): EVERY
        // keystroke is editor text. This must happen before command stacking
        // so literal semicolons survive, and before `/lua` so editor text never
        // becomes local code by accident.
        if let scriptEngine, await scriptEngine.automationsSuspended {
            try await sendLine(command)
            return
        }
        // `/lua …` bypasses command stacking: Lua statements are `;`-separated
        // (and a `;` can sit inside a string literal), so splitting first would
        // chop the chunk. Treat the whole line after `/lua ` as one Lua chunk.
        // (A `/lua` stacked *after* another command is still handled per-piece
        // in dispatchSingleCommand.)
        if let code = Self.luaConsoleCode(command) {
            await runLuaConsole(code)
            return
        }
        // Command stacking (Aardwolf/MUSHclient): split on `;` (`;;` = literal
        // `;`). A trailing empty piece is dropped; a lone empty line falls
        // through to dispatchSingleCommand as a bare-Enter nudge.
        let pieces = CommandStack.split(command)
        for (index, piece) in pieces.enumerated() {
            if piece.isEmpty, pieces.count > 1 { continue }
            let armBefore = await mapper?.walkArmGeneration ?? 0
            try await dispatchSingleCommand(piece)
            // If this piece started a `mapper goto`, the rest of the stacked
            // line must wait for arrival (released on `.walkCompleted`) — the
            // same hold a multi-line macro gets in `fire(.command)`. Skip the
            // trailing-empty pieces the loop itself ignores.
            let remaining = pieces[(index + 1)...].filter { !($0.isEmpty && pieces.count > 1) }
            if await holdBatchIfWalkArmed(armBefore: armBefore, remaining: Array(remaining)) {
                return
            }
        }
    }

    /// Route one (already unstacked) command through the in-app pipeline.
    private func dispatchSingleCommand(_ command: String) async throws {
        // A bare Enter is a wire signal (prompt refresh / pager advance), not a
        // command: send it raw, bypassing mapper/S&D/alias expansion — as
        // MUSHclient's `Execute` does ("empty line - just send it"). Else a
        // loaded catch-all alias (`match="*"`/`^(.*)$`) eats the empty string.
        if command.isEmpty {
            try await sendLine(command)
            return
        }
        // `/lua …` — evaluate one-off Lua on the script engine (#41), not the MUD.
        if let code = Self.luaConsoleCode(command) {
            await runLuaConsole(code)
            return
        }
        // `feeds` (#87) is Proteles' own: the game feeds it reads.
        if let feeds = FeedsCommand.parse(command) {
            await runFeedsCommand(feeds)
            return
        }
        // Native `mapper …` commands are handled in-app, not sent to the MUD.
        if command.split(separator: " ").first?.lowercased() == "mapper", let mapper {
            await applyScriptEffects(mapper.handleCommand(command))
            return
        }
        // Search-and-Destroy's own commands (xcp/nx/qs/…) are intercepted by
        // its aliases before the normal path.
        if await handleSearchAndDestroyCommand(command) {
            return
        }
        if let scriptEngine {
            switch await scriptEngine.expandInputForDispatch(command) {
            case .effects(let effects):
                await applyScriptEffects(effects)
            case .passthrough(let command):
                await sendCommandThroughPlugins(command)
            }
            await persistVariablesIfDirty()
            // A command may schedule a one-shot (a plugin's wait.make/DoAfter
            // coroutine, e.g. dinv's build queue). The loop idles when no timers
            // remain, so re-arm it — else the resume (and its sends) never fire.
            await rearmTimerLoopIfScriptScheduled()
        } else {
            try await sendLine(command)
        }
    }
}
