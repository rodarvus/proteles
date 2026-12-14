import Foundation

/// The command line's memory between keystrokes, for the iOS field (I4, #98):
/// history recall, the stash, and the word-completion cycle.
///
/// Pure, so the rules are tested without UIKit. The field owns the text; it
/// tells this what happened (a submit, an edit) and asks it what to show
/// (a recalled line, the stashed draft, the next completion).
///
/// Two lines never enter history: one typed while the game has echo off (a
/// password at its prompt), and one that carries a password as an argument
/// (``SensitiveCommands``). History is persisted on iOS, so either would
/// otherwise be written to the device.
public struct CommandLineState: Sendable, Equatable {
    public private(set) var history: CommandHistory
    public private(set) var stash = ""
    public private(set) var cycle = CompletionCycle()

    public init(history: CommandHistory = CommandHistory()) {
        self.history = history
    }

    /// The field's text was edited by the player: any completion cycle and
    /// history walk ends.
    public mutating func edited() {
        cycle.end()
        history.resetNavigation()
    }

    /// `text` was sent. Records it unless the game had echo off or the line
    /// carries a password. Returns whether it was recorded.
    @discardableResult
    public mutating func submitted(_ text: String, echoOff: Bool) -> Bool {
        cycle.end()
        guard !echoOff, SensitiveCommands.masked(text) == nil else {
            history.resetNavigation()
            return false
        }
        let before = history.entries
        history.record(text)
        return history.entries != before
    }

    /// The previous (older) history line, keeping `current` as the draft on
    /// the first step; `nil` at the oldest entry or with no history.
    public mutating func recallPrevious(current: String) -> String? {
        cycle.end()
        return history.recallPrevious(currentText: current)
    }

    /// The next (newer) history line, or the draft past the newest; `nil`
    /// when not walking history.
    public mutating func recallNext() -> String? {
        cycle.end()
        return history.recallNext()
    }

    /// Swap `current` with the stash, returning what the field should show.
    public mutating func swapStash(current: String) -> String {
        edited()
        let shown = stash
        stash = current
        return shown
    }

    /// The next completion for `line` (starting a cycle if none is active),
    /// or `nil` when there's nothing to complete.
    public mutating func complete(
        forward: Bool,
        line: String,
        vocabulary: CompletionVocabulary
    ) -> String? {
        history.resetNavigation()
        return cycle.step(forward: forward, line: line, vocabulary: vocabulary)
    }

    /// End a completion cycle (Esc). Returns whether one was active.
    @discardableResult
    public mutating func endCompletion() -> Bool {
        cycle.end()
    }

    /// The most recent commands, newest first, for the history menu.
    public func recentCommands(limit: Int) -> [String] {
        Array(history.entries.reversed().prefix(max(limit, 0)))
    }
}

/// Saves and loads a command history as a JSON array of lines, oldest first.
/// iOS keeps one file per world (I4, #98); a missing or unreadable file is an
/// empty history.
public enum CommandHistoryFile {
    public static func load(from url: URL, capacity: Int = 1000) -> CommandHistory {
        var history = CommandHistory(capacity: capacity)
        guard let data = try? Data(contentsOf: url),
              let lines = try? JSONDecoder().decode([String].self, from: data)
        else { return history }
        for line in lines where SensitiveCommands.masked(line) == nil {
            history.record(line)
        }
        return history
    }

    public static func save(_ history: CommandHistory, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(history.entries)
        try data.write(to: url, options: .atomic)
    }
}
