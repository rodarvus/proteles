import Foundation

/// #87: per character, check the server-side settings Proteles reads, offer
/// once to turn on what's off, then re-check quietly at each login
/// (`docs/plans/TAG_SETUP_PROPOSAL.md`; D-130, D-131, D-133). Nothing here
/// ever turns a game setting off, and nothing is changed without the player's
/// yes. The parsing and decisions are ``TagsTableReader``,
/// ``FeedSettingsReport`` and ``SolicitedBlocks``; this file sends, hides the
/// replies, and talks to the player.
extension SessionController {
    /// Let plugins' own login commands (S&D's `tags roomchars on`, Rich
    /// Exits' `tags exits on`) reach the wire before the check's `tags`, so
    /// the table it reads already reflects them.
    static let feedCheckDelay: Duration = .seconds(3)

    private static let noteColour = "#7FB2E5"

    // MARK: - Login

    /// From each `room.info`: schedule the login check once per connection,
    /// once the character is in game.
    func scheduleLoginFeedCheckIfDue() async {
        guard seenCharInGame, !feedSetup.loginCheckScheduled, connection != nil else { return }
        guard let character = await gmcpState.state.base?.name, !character.isEmpty else { return }
        feedSetup.loginCheckScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.feedCheckDelay)
            await self?.beginLoginFeedCheck(character: character)
        }
    }

    func beginLoginFeedCheck(character: String) async {
        guard connection != nil else { return }
        let record = Self.feedSetupStore()?.load(character: character) ?? CharacterFeedSetupRecord()
        if record.accepted { await sendFeedBaselines() }
        guard !record.checksOff else { return }
        if arrivalState.isGuiding, !record.offered, isNewCharacter { return }
        await beginFeedCheck(.login, character: character)
    }

    // MARK: - The check

    func beginFeedCheck(_ reason: FeedSetupSession.Reason, character: String) async {
        feedSetup.check = FeedSetupSession.Check(reason: reason, character: character, openedAt: Date())
        await sendGMCP("config invmon")
        try? await sendLine("tags")
    }

    /// Keep the latest packet per package (for `gmcpval`-style reads), and let
    /// the feed setup hear `config` replies. Split out of `dispatchGMCP` for
    /// its length budget.
    func recordLatestGMCP(_ message: GMCPMessage) {
        let package = message.package.lowercased()
        latestGMCPByPackage[package] = message.json
        noteFeedSetupGMCP(package: package, json: message.json)
    }

    /// GMCP `config` replies carry `invmon` (dinv asks for it too).
    func noteFeedSetupGMCP(package: String, json: String) {
        guard package == "config", let invmon = FeedSetupSession.invmon(fromConfig: json) else { return }
        feedSetup.invmon = invmon
    }

    /// Whether to hide `line`: part of a reply this flow asked for. Only the
    /// `isListening` check runs when nothing is open.
    func feedSetupGag(_ line: Line) async -> Bool {
        guard feedSetup.isListening else { return false }
        let now = Date()
        if var check = feedSetup.check {
            if now.timeIntervalSince(check.openedAt) > FeedSetupSession.window {
                feedSetup.check = nil
                if check.reason != .login { await noteFeedSetup("Proteles: the game didn't answer `tags`.") }
            } else {
                switch check.reader.consume(line.text) {
                case .pass:
                    feedSetup.check = check
                case .gag:
                    feedSetup.check = check
                    return true
                case .finished:
                    feedSetup.check = nil
                    await finishFeedCheck(check)
                    return true
                }
            }
        }
        if let until = feedSetup.confirmationsUntil {
            if now > until {
                feedSetup.confirmationsUntil = nil
            } else if FeedSetupConfirmation.matches(line.text) {
                return true
            }
        }
        return baselineGag(line, now: now)
    }

    private func baselineGag(_ line: Line, now: Date) -> Bool {
        guard var baseline = feedSetup.baseline else { return false }
        if let opened = feedSetup.baselineOpenedAt, now.timeIntervalSince(opened) > FeedSetupSession.window {
            feedSetup.baseline = nil
            return false
        }
        let hidden = baseline.consume(line.text)
        feedSetup.baseline = baseline.isFinished ? nil : baseline
        return hidden
    }

    private func finishFeedCheck(_ check: FeedSetupSession.Check) async {
        var report = check.reader.report
        report.invmon = feedSetup.invmon
        let missing = report.missing
        let store = Self.feedSetupStore()
        var record = store?.load(character: check.character) ?? CharacterFeedSetupRecord()
        switch check.reason {
        case .login:
            if !record.offered {
                record.offered = true
                store?.save(record, character: check.character)
                feedSetupEventsContinuation.yield(.offer(FeedOffer(
                    character: check.character,
                    missing: missing
                )))
            } else if !missing.isEmpty {
                let names = missing.map(\.displayName).joined(separator: ", ")
                let (verb, pronoun) = missing.count == 1 ? ("is", "it") : ("are", "them")
                await noteFeedSetup(
                    "Proteles: \(names) \(verb) off. "
                        + "Type `feeds` for details, `feeds on` to turn \(pronoun) on, "
                        + "or `feeds off` to stop these checks."
                )
            }
        case .status:
            await printFeedStatus(report, character: check.character, record: record)
        case .enable:
            record.offered = true
            record.accepted = true
            record.checksOff = false
            store?.save(record, character: check.character)
            await enableFeeds(missing, character: check.character)
        case .recheck:
            let names = missing.map(\.displayName).joined(separator: ", ")
            await noteFeedSetup(
                missing.isEmpty
                    ? "Proteles: game feeds are on."
                    : "Proteles: still off: \(names). Type `feeds` for details."
            )
        }
    }

    // MARK: - The player's answers

    /// The dialog's answer for `offer`.
    public func respondToFeedOffer(_ offer: FeedOffer, choice: FeedOfferChoice, dontCheckAgain: Bool) async {
        let store = Self.feedSetupStore()
        var record = store?.load(character: offer.character) ?? CharacterFeedSetupRecord()
        record.offered = true
        if dontCheckAgain { record.checksOff = true }
        switch choice {
        case .turnOn:
            record.accepted = true
            store?.save(record, character: offer.character)
            await enableFeeds(offer.missing, character: offer.character)
        case .showCommands:
            store?.save(record, character: offer.character)
            let commands = offer.missing.map(\.enableCommand)
            if !commands.isEmpty {
                await noteFeedSetup("Proteles: to turn them on, type: \(commands.joined(separator: " ; "))")
            }
            await noteFeedSetup(
                "Proteles: `feeds on` does it for you, and keeps your worn gear and spellbook "
                    + "current at each login."
            )
        case .notNow:
            store?.save(record, character: offer.character)
            await noteFeedSetup("Proteles: type `feeds` to check again, or `feeds on` to turn them on.")
        }
    }

    /// Send what turns `missing` on, hide the confirmations, ask for the
    /// baselines, and check once more. `invmon` is a toggle: it's only in
    /// `missing` when GMCP said it's off.
    private func enableFeeds(_ missing: [FeedSetting], character: String) async {
        feedSetupEventsContinuation.yield(.enableCleanMarkers)
        await sendFeedBaselines()
        guard !missing.isEmpty else {
            await noteFeedSetup("Proteles: game feeds are on.")
            return
        }
        feedSetup.confirmationsUntil = Date().addingTimeInterval(FeedSetupSession.window)
        for setting in missing where setting != .invmon || feedSetup.invmon == false {
            try? await sendLine(setting.enableCommand)
        }
        await beginFeedCheck(.recheck, character: character)
    }

    /// Ask for the worn-items and spellbook baselines once per connection,
    /// hiding their tag blocks (D-133). The state model reads them as it reads
    /// any list on the wire.
    func sendFeedBaselines() async {
        guard !feedSetup.baselinesSent else { return }
        feedSetup.baselinesSent = true
        feedSetup.baseline = SolicitedBlocks(expected: ["eqdata", "spellheaders", "recoveries"])
        feedSetup.baselineOpenedAt = Date()
        try? await sendLine("eqdata")
        try? await sendLine("slist")
    }

    // MARK: - `feeds`

    func runFeedsCommand(_ command: FeedsCommand) async {
        guard let character = await gmcpState.state.base?.name, !character.isEmpty else {
            await noteFeedSetup("Proteles: `feeds` works once you're in the game.")
            return
        }
        switch command {
        case .status:
            await beginFeedCheck(.status, character: character)
        case .on:
            await beginFeedCheck(.enable, character: character)
        case .off:
            let store = Self.feedSetupStore()
            var record = store?.load(character: character) ?? CharacterFeedSetupRecord()
            record.offered = true
            record.checksOff = true
            store?.save(record, character: character)
            await noteFeedSetup(
                "Proteles: login checks of game feeds are off for \(character). "
                    + "Nothing in the game was changed. Type `feeds on` to turn them back on."
            )
        case .usage:
            await noteFeedSetup(
                "Proteles: `feeds` shows the game feeds Proteles reads; `feeds on` turns on what's off; "
                    + "`feeds off` stops the login checks (it never turns a game setting off)."
            )
        }
    }

    private func printFeedStatus(
        _ report: FeedSettingsReport,
        character: String,
        record: CharacterFeedSetupRecord
    ) async {
        await noteFeedSetup("Proteles: game feeds for \(character):")
        for setting in FeedSetting.allCases {
            let state = switch report.isOn(setting) {
            case true?: "on "
            case false?: "OFF"
            case nil: " ? "
            }
            await noteFeedSetup("  \(state)  \(setting.displayName): \(setting.purpose)")
        }
        let checks = record.checksOff ? "off" : "on"
        await noteFeedSetup(
            "Login checks are \(checks). `feeds on` turns on what's off; `feeds off` stops the checks."
        )
    }

    private func noteFeedSetup(_ text: String) async {
        await applyScriptEffects([.colourNote([NoteSegment(text: text, foreground: Self.noteColour)])])
    }

    static func feedSetupStore() -> CharacterFeedSetupStore? {
        CharacterFeedSetupStore.standard()
    }
}
