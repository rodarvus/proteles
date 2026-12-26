#if os(iOS)
    import Foundation
    import MudCore
    import Observation
    import UIKit

    /// The iOS command line (I4, #98): one per world, owned by the app and
    /// shared by the field, the input bar's history button and the accessory
    /// row. The rules live in ``CommandLineState``; this holds the live field
    /// and turns the player's actions into edits of it.
    ///
    /// What it does that the I1 field didn't: history recall (and a menu of
    /// recent commands), word completion with candidates and a ghost hint, a
    /// stash, script edits of the line, masked entry while the game has echo
    /// off, and the user's key layers on a hardware keyboard.
    @MainActor
    @Observable
    public final class CommandLineController {
        /// Sends a line (the app routes it to the session).
        @ObservationIgnored public var onSubmit: (String) -> Void = { _ in }
        /// The live completion vocabulary, built on demand.
        @ObservationIgnored public var vocabulary: () -> CompletionVocabulary = {
            CompletionVocabulary(contextWords: [], recentWords: [])
        }

        /// Resolves a hardware-key chord through the user's macro, keypad and
        /// button-hotkey layers (`MacroKeyDispatch`), given whether the line
        /// is empty.
        @ObservationIgnored public var onMacroKey: ((KeyChord, Bool) -> MacroKeyOutcome)?

        /// True while the game has echo off: the field masks what's typed, and
        /// the line stays out of history, completion and the ghost hint.
        public var echoOff = false {
            didSet {
                guard echoOff != oldValue else { return }
                field?.setMasked(echoOff)
                refreshSuggestions()
            }
        }

        /// What the empty field asks for.
        public enum Prompt: String, Sendable {
            case command = "Send command..."
            case answer = "Your answer"
            case password = "Password"
        }

        public var prompt = Prompt.command {
            didSet {
                if prompt != oldValue { field?.placeholder = prompt.rawValue }
            }
        }

        /// Reads the session's echo state synchronously, at the moment of
        /// sending.
        @ObservationIgnored public var isServerEchoing: (() -> Bool)?

        /// Keep the sent command in the field, selected (the Mac's "Keep
        /// command after sending" setting, shared through the same key).
        @ObservationIgnored public var keepLastCommand = false

        /// The best completions for the word being typed (full words, best
        /// first), for the accessory row's chips.
        public private(set) var candidates: [String] = []
        /// The most recent commands, newest first, for the history menu.
        public private(set) var recentCommands: [String] = []

        @ObservationIgnored private var state: CommandLineState
        @ObservationIgnored private var historyURL: URL?
        @ObservationIgnored weak var field: CommandTextField?
        @ObservationIgnored private var editsTask: Task<Void, Never>?
        @ObservationIgnored private var saveTask: Task<Void, Never>?

        /// How many commands the history menu lists.
        static let recentLimit = 20
        /// How many candidate chips the accessory row shows.
        static let candidateLimit = 3

        /// - Parameter historyURL: where the active world's history is kept;
        ///   `nil` keeps it in memory only.
        public init(historyURL: URL? = nil) {
            self.historyURL = historyURL
            let history = historyURL.map { CommandHistoryFile.load(from: $0) } ?? CommandHistory()
            state = CommandLineState(history: history)
            recentCommands = state.recentCommands(limit: Self.recentLimit)
        }

        /// The world whose history the line uses: loads it from `url` (once
        /// per world; the same URL again is a no-op).
        public func useHistory(at url: URL?) {
            guard url != historyURL else { return }
            historyURL = url
            state = CommandLineState(history: url
                .map { CommandHistoryFile.load(from: $0) } ?? CommandHistory())
            recentCommands = state.recentCommands(limit: Self.recentLimit)
        }

        /// Apply the session's script edits of the command line (replace,
        /// paste, select), as the Mac's field does. Binds once: the stream
        /// has a single consumer for the app's life.
        public func bind(edits: AsyncStream<CommandInputEdit>) {
            guard editsTask == nil else { return }
            editsTask = Task { @MainActor [weak self] in
                for await edit in edits {
                    self?.apply(edit)
                }
            }
        }

        // MARK: - The player's actions

        /// Send what's in the field, record it (unless masked or echo-off),
        /// and clear the field.
        func submit() {
            let text = field?.text ?? ""
            // The session's own state at this moment, not only the observed
            // one, which can miss a quick off-and-on (I4, 2026-12-14).
            let echoOff = echoOff || (isServerEchoing?() ?? false)
            if state.submitted(text, echoOff: echoOff) {
                recentCommands = state.recentCommands(limit: Self.recentLimit)
                saveHistory()
            }
            onSubmit(text)
            let kept = CommandLineState.lineAfterSubmit(text, keepLast: keepLastCommand, echoOff: echoOff)
            setText(kept)
            if !kept.isEmpty { field?.selectAll(nil) }
        }

        /// ↑: the previous command.
        public func recallPrevious() {
            guard let line = state.recallPrevious(current: field?.text ?? "") else { return }
            setText(line)
        }

        /// ↓: the next command, or the draft.
        public func recallNext() {
            guard let line = state.recallNext() else { return }
            setText(line)
        }

        /// Put a command from the history menu in the field, unsent.
        public func recall(_ command: String) {
            state.edited()
            setText(command)
            field?.becomeFirstResponder()
        }

        /// Swap the draft with the stash.
        func swapStash() {
            setText(state.swapStash(current: field?.text ?? ""))
        }

        /// Tab / Shift-Tab: the next completion in the cycle.
        func complete(forward: Bool) {
            guard !echoOff, let field else { return }
            guard let line = state.complete(
                forward: forward,
                line: field.text ?? "",
                vocabulary: vocabulary()
            ) else { return }
            setText(line, keepCycle: true)
        }

        /// Esc: end a completion cycle. Returns whether one was active.
        func endCompletion() -> Bool {
            state.endCompletion()
        }

        /// Replace the word being typed with `word` (a candidate chip) and add
        /// a space, ready for the next word.
        func accept(candidate word: String) {
            guard let field else { return }
            let line = field.text ?? ""
            guard let (_, range) = InputCompletion.currentWord(in: line, caret: line.count) else { return }
            state.edited()
            setText(String(line[..<range.lowerBound]) + word + " ")
        }

        /// → on a hardware keyboard: take the ghost hint. Returns whether
        /// there was one.
        func acceptGhost() -> Bool {
            guard let field, let ghost = field.ghostSuffix, !ghost.isEmpty else { return false }
            state.edited()
            setText((field.text ?? "") + ghost)
            return true
        }

        /// Hide the software keyboard (the button tray comes back).
        public func dismissKeyboard() {
            field?.resignFirstResponder()
        }

        /// Bring the keyboard up.
        public func focus() {
            field?.becomeFirstResponder()
        }

        /// Whether nothing is typed.
        public var hasNoText: Bool {
            isEmpty
        }

        /// The player typed: end any cycle or history walk and refresh the
        /// suggestions.
        func textEdited() {
            state.edited()
            refreshSuggestions()
        }

        /// Whether the field is empty (macro context).
        var isEmpty: Bool {
            (field?.text ?? "").isEmpty
        }

        // MARK: - Internals

        private func apply(_ edit: CommandInputEdit) {
            guard let field else { return }
            state.edited()
            switch edit.kind {
            case .set:
                setText(edit.text)
            case .paste:
                field.insertText(edit.text)
                refreshSuggestions()
            case .select:
                field.select(startColumn: edit.startColumn, endColumn: edit.endColumn)
            }
        }

        private func setText(_ text: String, keepCycle: Bool = false) {
            field?.text = text
            if !keepCycle { state.endCompletion() }
            refreshSuggestions()
        }

        /// Recompute the ghost hint and the candidate chips for the line.
        func refreshSuggestions() {
            guard let field else { return }
            let line = field.text ?? ""
            guard !echoOff, !line.isEmpty else {
                field.ghostSuffix = nil
                candidates = []
                field.show(candidates: [])
                return
            }
            let vocabulary = vocabulary()
            let caret = line.count
            field.ghostSuffix = vocabulary.ghostSuffix(inLine: line, caret: caret)
            candidates = Array(vocabulary.completions(inLine: line, caret: caret).prefix(Self.candidateLimit))
            field.show(candidates: candidates)
        }

        private func saveHistory() {
            guard let historyURL else { return }
            let history = state.history
            // Chained, so an older save never lands after a newer one.
            saveTask = Task.detached(priority: .utility) { [previous = saveTask] in
                await previous?.value
                try? CommandHistoryFile.save(history, to: historyURL)
            }
        }
    }
#endif
