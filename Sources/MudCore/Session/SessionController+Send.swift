import Foundation

/// Low-level outbound primitives, split from ``SessionController`` for the file
/// budget: a single line (text + `\r\n`) and raw bytes (verbatim).
public extension SessionController {
    /// Send a user-typed command (aliases when a script engine is present, else
    /// verbatim; `\r\n` appended). Tracks `quit` so the ensuing server close is
    /// a clean logout, not a dropped link that would autoreconnect.
    func send(_ submittedCommand: String) async throws {
        noteUserCommand()
        try await submit(submittedCommand)
    }

    /// The player sent something: tell ``userCommands``.
    internal func noteUserCommand() {
        userCommandsContinuation.yield()
    }

    /// ``send(_:)`` without announcing a player command: for commands the
    /// session releases itself (a batch held behind a walk), which must not
    /// move the reader's view.
    internal func submit(_ submittedCommand: String) async throws {
        // Typed input cuts stale speech (community canon, `tts enter` toggles)
        // - including the bare "press Enter to shut it up" reflex.
        interruptSpeechForTypedCommand()
        // A copied Proteles command hyperlink behaves exactly like clicking it:
        // decode the strict path-only URI before echoing or dispatching it. A
        // malformed/nested command URI is consumed locally, never sent to the
        // MUD as an accidental player command.
        let command: String
        if CommandLinkURI.isCommandURI(submittedCommand) {
            guard let decoded = CommandLinkURI.decode(submittedCommand) else {
                await echoSystemNote("Invalid Proteles command link.")
                return
            }
            command = decoded
        } else {
            command = submittedCommand
        }
        // A bare Enter means nothing at the login prompts but restarts
        // Aardwolf's name flow and strands autologin (the 2026-06-11 resume
        // incident: stray empties dead-ended the login). Drop empties while
        // autologin is mid-flight; the MOTD's "Press Return" comes after.
        if autologin != nil, command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }
        expectsCleanClose = Self.isLogoutQuit(command)
        // Don't drop the resume breadcrumb here - Aardwolf can REFUSE a quit
        // (combat, confirmation) and leave you connected. We only treat it as a
        // clean end if the server actually closes soon after (see
        // ``handleByteStreamEnded`` + ``cleanQuitWindow``). Record when the quit
        // was sent; a non-quit command clears it (you're plainly still playing).
        quitSentAt = expectsCleanClose ? .now : nil
        // The question this answers goes above it (#126).
        await settleLoginQuestion()
        noteArrivalAnswer(command)
        // Echo typed input (dimmed) so it's visible - e.g. while writing a note.
        // Suppressed when the server echoes (passwords) and for the bare
        // prompt-refresh Enter; the transcript tap is gated the same way.
        if !serverEcho, !command.isEmpty {
            // A password argument (`classchange <password> …`) is masked in
            // the echo, so it never reaches the scrollback or the recording.
            let shown = SensitiveCommands.masked(command) ?? command
            await recordDisplayed(Self.inputEchoLine(shown), kind: .userInput)
            logTranscript(.input, shown)
        }
        armMarketCapture(for: command)
        try await dispatchCommand(command)
    }

    /// Send a single line to the MUD (raw text + `\r\n`), bypassing alias
    /// expansion. Used for internal sends (autologin, applied effects).
    /// `redactInTranscript` hides secrets (the autologin password) from the
    /// debug transcript while still sending them on the wire. So does the
    /// server's echo being off (a password prompt answered by hand), and a
    /// password argument is masked (``SensitiveCommands``).
    func sendLine(_ text: String, redactInTranscript: Bool = false) async throws {
        let logged = redactInTranscript || serverEcho
            ? SensitiveCommands.redaction
            : SensitiveCommands.masked(text) ?? text
        logTranscript(.send, logged)
        // Every command passes here, whoever sent it: a whole-room `consider`
        // opens the state model's window on its output (S0b item 2). It's
        // opened before the bytes leave, so the output can't arrive first.
        if !redactInTranscript, ConsiderWindow.isRoomConsider(text) {
            await scriptEngine?.noteRoomConsider()
        }
        try await sendRaw(Array((text + "\r\n").utf8))
    }

    /// Send raw bytes verbatim (no line terminator added).
    func sendRaw(_ bytes: [UInt8]) async throws {
        guard let connection else { throw SessionError.notConnected }
        lastOutboundActivity = Date()
        // Time the actual socket write. The `.send` transcript line is logged
        // before this await (it records intent); if the write itself stalls,
        // that's an outbound-path delay we otherwise can't see in a recording
        // (which only tees inbound). Surface a slow write so a "command response
        // was late" report can be pinned to our side vs the server/network.
        let writeStart = Date()
        do {
            try await connection.send(bytes)
            let elapsed = Date().timeIntervalSince(writeStart)
            if elapsed > 0.25 {
                logTranscript(.note, "[slow-send] \(bytes.count)B socket write took \(Int(elapsed * 1000))ms")
            }
        } catch let error as NetworkConnection.ConnectionError {
            switch error {
            case .notConnected:
                throw SessionError.notConnected
            default:
                throw SessionError.sendFailed(error.localizedDescription)
            }
        }
    }
}
