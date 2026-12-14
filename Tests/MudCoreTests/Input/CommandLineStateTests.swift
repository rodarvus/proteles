import Foundation
@testable import MudCore
import Testing

/// The iOS command line's memory (I4, #98): history, the stash, completion,
/// and what never enters history.
@Suite("CommandLineState")
struct CommandLineStateTests {
    @Test("A submitted command is recorded and recalled with its draft kept")
    func recall() {
        var state = CommandLineState()
        state.submitted("look", echoOff: false)
        state.submitted("score", echoOff: false)
        #expect(state.recallPrevious(current: "draft") == "score")
        #expect(state.recallPrevious(current: "ignored") == "look")
        #expect(state.recallPrevious(current: "ignored") == nil)
        #expect(state.recallNext() == "score")
        #expect(state.recallNext() == "draft")
    }

    @Test("A line typed with echo off is never recorded")
    func echoOff() {
        var state = CommandLineState()
        #expect(state.submitted("hunter2", echoOff: true) == false)
        #expect(state.history.entries.isEmpty)
    }

    @Test("A line carrying a password is never recorded")
    func sensitive() {
        var state = CommandLineState()
        #expect(state.submitted("classchange hunter2 ranger", echoOff: false) == false)
        #expect(state.submitted("classc 'hunter 2' ranger", echoOff: false) == false)
        #expect(state.history.entries.isEmpty)
    }

    @Test("The stash swaps the draft and gives it back")
    func stash() {
        var state = CommandLineState()
        let empty = state.swapStash(current: "cast 'spellup")
        #expect(empty.isEmpty)
        #expect(state.swapStash(current: "tell bob hi") == "cast 'spellup")
        #expect(state.stash == "tell bob hi")
    }

    @Test("Completion cycles, and an edit ends the cycle")
    func completion() {
        var state = CommandLineState()
        let vocabulary = CompletionVocabulary(contextWords: ["Galadon", "gargoyle"], recentWords: [])
        #expect(state.complete(forward: true, line: "kill ga", vocabulary: vocabulary) == "kill Galadon")
        #expect(state.complete(forward: true, line: "x", vocabulary: vocabulary) == "kill gargoyle")
        state.edited()
        #expect(!state.cycle.isActive)
        #expect(state.complete(forward: true, line: "kill ga", vocabulary: vocabulary) == "kill Galadon")
        let ended = state.endCompletion()
        #expect(ended)
    }

    @Test("Keeping the last command: the line stays, but never a password or an empty line")
    func keepLast() {
        #expect(CommandLineState.lineAfterSubmit("kill rat", keepLast: true, echoOff: false) == "kill rat")
        #expect(CommandLineState.lineAfterSubmit("kill rat", keepLast: false, echoOff: false).isEmpty)
        #expect(CommandLineState.lineAfterSubmit("hunter2", keepLast: true, echoOff: true).isEmpty)
        #expect(CommandLineState.lineAfterSubmit("classchange hunter2 x", keepLast: true, echoOff: false)
            .isEmpty)
        #expect(CommandLineState.lineAfterSubmit("", keepLast: true, echoOff: false).isEmpty)
    }

    @Test("Recent commands come newest first, limited")
    func recent() {
        var state = CommandLineState()
        for command in ["a", "b", "c"] {
            state.submitted(command, echoOff: false)
        }
        #expect(state.recentCommands(limit: 2) == ["c", "b"])
    }

    @Test("History survives a save and load; masked lines are dropped on load")
    func persistence() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("proteles-history-\(UUID().uuidString)")
            .appendingPathComponent("world.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var history = CommandHistory()
        history.record("look")
        history.record("score")
        try CommandHistoryFile.save(history, to: url)
        // A file written by hand (or an older build) with a password line.
        #expect(CommandHistoryFile.load(from: url).entries == ["look", "score"])
        try JSONEncoder().encode(["look", "classchange hunter2 ranger"]).write(to: url)
        #expect(CommandHistoryFile.load(from: url).entries == ["look"])
    }

    @Test("A missing file is an empty history")
    func missingFile() {
        let url = URL(fileURLWithPath: "/nonexistent/proteles/history.json")
        #expect(CommandHistoryFile.load(from: url).entries.isEmpty)
    }
}
