import Foundation

/// Global quests you can join (D-144): the iOS Search-and-Destroy card's
/// "Join global quest" line and the G on its rail badge. The reading is
/// ``GlobalQuestTracker``; this file feeds it lines and the character's
/// level, asks `gq list` once per login (hiding its table), and publishes
/// the result on ``joinableGlobalQuests``. Nothing runs until the app asks.
public extension SessionController {
    /// Start tracking joinable global quests. Called once at launch by the
    /// iOS app; the Mac never calls it, so its sessions are unchanged.
    func trackGlobalQuests() {
        globalQuestTrackingEnabled = true
    }
}

extension SessionController {
    /// How long after login the quiet `gq list` goes out: after the plugins'
    /// own login commands and #87's `tags` check (``feedCheckDelay``).
    static let globalQuestListDelay: Duration = .seconds(5)
    /// How long the quiet list's table is hidden once asked for.
    static let globalQuestListWindow: TimeInterval = 15

    /// Read one line. Returns true when it is part of the quiet login
    /// `gq list` table, which the caller hides.
    func observeGlobalQuestLine(_ line: Line) -> Bool {
        let before = globalQuests.joinable
        let wasReading = globalQuests.isReadingListing
        let disposition = globalQuests.observe(line.text)
        publishGlobalQuestsIfChanged(from: before)
        guard let until = globalQuestListQuietUntil else { return false }
        if Date() > until {
            globalQuestListQuietUntil = nil
            return false
        }
        if disposition == .listing { return true }
        // The first line after the table ends the quiet window and is shown.
        if wasReading { globalQuestListQuietUntil = nil }
        return false
    }

    /// `char.status` carries the level a quest's range is checked against.
    func noteGlobalQuestLevel(fromCharStatus json: String) {
        guard globalQuestTrackingEnabled,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let level = (object["level"] as? NSNumber)?.intValue
        else { return }
        let before = globalQuests.joinable
        globalQuests.observe(level: level)
        publishGlobalQuestsIfChanged(from: before)
    }

    /// From each `room.info`: once per connection, in game, ask `gq list`
    /// so a quest announced before this connection is offered too.
    func scheduleGlobalQuestListIfDue() {
        guard globalQuestTrackingEnabled, seenCharInGame, !globalQuestListScheduled, connection != nil
        else { return }
        globalQuestListScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.globalQuestListDelay)
            await self?.sendQuietGlobalQuestList()
        }
    }

    private func sendQuietGlobalQuestList() async {
        guard connection != nil else { return }
        globalQuestListQuietUntil = Date().addingTimeInterval(Self.globalQuestListWindow)
        try? await sendLine("gq list")
    }

    /// A new connection starts with nothing known.
    func resetGlobalQuests() {
        let before = globalQuests.joinable
        globalQuests = GlobalQuestTracker()
        globalQuestListScheduled = false
        globalQuestListQuietUntil = nil
        publishGlobalQuestsIfChanged(from: before)
    }

    private func publishGlobalQuestsIfChanged(from before: [JoinableGlobalQuest]) {
        guard globalQuests.joinable != before else { return }
        joinableGlobalQuestsContinuation.yield(globalQuests.joinable)
    }
}
