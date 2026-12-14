/// The state of one word-completion cycle on the command line: the full-line
/// candidates for the word at the caret, and which one is showing.
///
/// The first step builds the candidates and shows the best (or, going
/// backwards, the last); each further step moves to the next or previous,
/// wrapping. Any edit that isn't a step ends the cycle. The line before the
/// word is kept, so completing `tell bo` only replaces `bo`.
///
/// Pure, so the iOS field's completion is testable without UIKit (I4, #98).
/// The macOS field keeps equivalent bookkeeping in its coordinator.
public struct CompletionCycle: Sendable, Equatable {
    /// Full-line candidates (the text before the word + a completion).
    public private(set) var candidates: [String] = []
    public private(set) var index = 0

    public init() {}

    /// Whether a cycle is in progress.
    public var isActive: Bool {
        !candidates.isEmpty
    }

    /// The line currently showing, or `nil` when no cycle is active.
    public var current: String? {
        isActive ? candidates[index] : nil
    }

    /// Advance the cycle and return the line to show. Starts a cycle from
    /// `line` (the whole field, caret at its end) when none is active; returns
    /// `nil` if there's nothing to complete.
    public mutating func step(
        forward: Bool,
        line: String,
        vocabulary: CompletionVocabulary
    ) -> String? {
        if isActive {
            let count = candidates.count
            index = forward ? (index + 1) % count : (index - 1 + count) % count
            return candidates[index]
        }
        let built = Self.candidates(for: line, vocabulary: vocabulary)
        guard !built.isEmpty else { return nil }
        candidates = built
        index = forward ? 0 : built.count - 1
        return candidates[index]
    }

    /// End the cycle, leaving the field as it is. Returns whether one was
    /// active.
    @discardableResult
    public mutating func end() -> Bool {
        let wasActive = isActive
        candidates = []
        index = 0
        return wasActive
    }

    /// Full-line candidates for the word at the end of `line`: empty when the
    /// line ends in a space (no word), or nothing matches.
    public static func candidates(for line: String, vocabulary: CompletionVocabulary) -> [String] {
        guard let (_, range) = InputCompletion.currentWord(in: line, caret: line.count) else {
            return []
        }
        let words = vocabulary.completions(inLine: line, caret: line.count)
        let before = String(line[..<range.lowerBound])
        return words.map { before + $0 }
    }
}
