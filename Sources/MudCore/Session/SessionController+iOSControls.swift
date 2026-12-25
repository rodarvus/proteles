import Foundation

/// What the iOS controls ask of the session beyond sending a command
/// (D-146, D-147).
public extension SessionController {
    /// The Consider list came into view or went out of it. While it's in view
    /// it refreshes itself, whatever the player's `conw on|area|off` says
    /// (``ConsiderFeature``). The Mac never calls this.
    func setConsiderWatched(_ watched: Bool) async {
        guard let scriptEngine else { return }
        let inGame = connection != nil && seenCharInGame
        await applyScriptEffects(scriptEngine.setConsiderWatched(watched, inGame: inGame))
    }

    /// Take one of the room's custom exits, by the Mapper's command for it.
    /// A plain one goes out as if typed. One with `wait(N)` pauses is paced
    /// as the Mapper's own walk paces it, so the pause never reaches the game.
    func takeCustomExit(_ command: String) async throws {
        guard WaitWalk.containsWait(command) else {
            try await send(command)
            return
        }
        guard connection != nil else { throw SessionError.notConnected }
        noteUserCommand()
        await recordDisplayed(Self.inputEchoLine(command), kind: .userInput)
        logTranscript(.input, command)
        await applyScriptEffects([.walkWithWaits(command: command, emitEndRunning: false)])
    }

    /// Ask the game what this room's custom exits are called: the `{exits}`
    /// line shows them only as `other`, but `exits` names each one. The
    /// question and its answer stay out of the output. Empty when the game
    /// names none, isn't connected, or doesn't answer in time.
    func nameCustomExits() async -> [NamedCustomExit] {
        guard connection != nil, seenCharInGame, pendingExitsInquiry == nil else { return [] }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            pendingExitsInquiry = PendingExitsInquiry(id: id, continuation: continuation)
            Task { [weak self] in
                try? await self?.sendLine("exits")
                try? await self?.sendLine("echo \(ExitsInquiry.endSentinel)")
                try? await Task.sleep(for: PendingExitsInquiry.window)
                await self?.finishExitsInquiry(id: id)
            }
        }
    }
}

/// An `exits` sent by ``SessionController/nameCustomExits()``, its answer
/// still coming in.
struct PendingExitsInquiry {
    /// How long the answer may take.
    static let window: Duration = .seconds(5)

    let id: UUID
    let continuation: CheckedContinuation<[NamedCustomExit], Never>
    var reader = ExitsInquiry()
}

extension SessionController {
    /// Read one line while an answer is due. Whether to hide it.
    func readExitsAnswer(_ line: Line) -> Bool {
        guard var pending = pendingExitsInquiry else { return false }
        let disposition = pending.reader.consume(line.text)
        pendingExitsInquiry = pending
        if disposition == .finished { finishExitsInquiry(id: pending.id) }
        return disposition != .pass
    }

    /// Hand over what was read, once.
    func finishExitsInquiry(id: UUID) {
        guard let pending = pendingExitsInquiry, pending.id == id else { return }
        pendingExitsInquiry = nil
        pending.continuation.resume(returning: pending.reader.exits)
    }
}

extension ScriptEngine {
    func setConsiderWatched(_ watched: Bool, inGame: Bool) -> [ScriptEffect] {
        nativePlugins.update(ConsiderFeature.self) { $0.setWatched(watched, inGame: inGame) }
    }
}
