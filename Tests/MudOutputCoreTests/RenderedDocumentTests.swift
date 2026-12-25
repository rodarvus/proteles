#if canImport(AppKit)
    import AppKit
#elseif canImport(UIKit)
    import UIKit
#endif
import Foundation
import MudCore
@testable import MudOutputCore
import Testing

/// `RenderedDocument` against a bare `NSTextStorage`, no window (#108).
/// Before the extraction these paths were reachable only through an
/// `NSTextView` in `MudOutputView_macOSTests`.
@Suite("RenderedDocument")
struct RenderedDocumentTests {
    private func makeDocument(evictionBatch: Int = 1000) -> RenderedDocument {
        var document = RenderedDocument(builder: AttributedStringBuilder(
            palette: .xtermDefault,
            font: .monospacedSystemFont(ofSize: 13, weight: .regular)
        ))
        document.evictionBatch = evictionBatch
        return document
    }

    private func line(_ id: UInt64, _ text: String) -> Line {
        Line(id: LineID(id), text: text)
    }

    private func appendAll(
        _ texts: [String],
        to document: inout RenderedDocument,
        storage: NSTextStorage
    ) -> FlushMutation {
        let events = texts.enumerated().map { ScrollbackEvent.appended(line(UInt64($0.offset), $0.element)) }
        return document.apply(events, to: storage, wallNow: Date())
    }

    @Test("Lines are joined by separators, with none after the last")
    func separators() {
        var document = makeDocument()
        let storage = NSTextStorage()
        let mutation = appendAll(["a", "bb", "ccc"], to: &document, storage: storage)

        #expect(storage.string == "a\nbb\nccc")
        #expect(mutation.didAppend)
        #expect(mutation.appendedCount == 3)
        // The separator counts toward the line before it.
        #expect(document.renderedLineSpans.map(\.utf16Length) == [2, 3, 3])
        #expect(document.lineCount == 3)
    }

    @Test("A snapshot renders like appends, and later appends continue it")
    func snapshotThenAppend() {
        var document = makeDocument()
        let storage = NSTextStorage()
        document.renderSnapshot([line(0, "one"), line(1, "two")], into: storage)
        _ = document.apply([.appended(line(2, "three"))], to: storage, wallNow: Date())

        #expect(storage.string == "one\ntwo\nthree")
        #expect(document.renderedLineSpans.map(\.id) == [LineID(0), LineID(1), LineID(2)])
    }

    @Test("Eviction is deferred until a full batch, then trimmed in one edit")
    func evictionBatching() {
        var document = makeDocument(evictionBatch: 3)
        let storage = NSTextStorage()
        _ = appendAll(["l0", "l1", "l2", "l3", "l4"], to: &document, storage: storage)

        let partial: [ScrollbackEvent] = [.evicted(LineID(0)), .evicted(LineID(1))]
        #expect(!document.willTrim(applying: partial))
        let first = document.apply(partial, to: storage, wallNow: Date())
        #expect(first.trimmedLines == 0)
        #expect(document.evictionBacklog == 2)
        #expect(storage.string == "l0\nl1\nl2\nl3\nl4")

        let completing: [ScrollbackEvent] = [.evicted(LineID(2))]
        #expect(document.willTrim(applying: completing))
        let second = document.apply(completing, to: storage, wallNow: Date())
        #expect(second.trimmedLines == 3)
        #expect(document.evictionBacklog == 0)
        #expect(storage.string == "l3\nl4")
        #expect(document.renderedLineSpans.map(\.id) == [LineID(3), LineID(4)])
    }

    @Test("A limit change forces a trim of the lines it evicted")
    func limitChangeForcesTrim() {
        var document = makeDocument()
        let storage = NSTextStorage()
        _ = appendAll(["a", "b", "c"], to: &document, storage: storage)

        let change: [ScrollbackEvent] = [.limitChanged(.limited(1), evicted: [LineID(0), LineID(1)])]
        #expect(document.willTrim(applying: change))
        let mutation = document.apply(change, to: storage, wallNow: Date())

        #expect(mutation.trimmedLines == 2)
        #expect(storage.string == "c")
        #expect(document.configuredLimit == .limited(1))
        #expect(document.lastLimitChangeOutcome == "limited-1-evicted-2-trimmed-2")
    }

    @Test("Removing the tail deletes the newest lines and the separator before them")
    func removeTail() {
        var document = makeDocument()
        let storage = NSTextStorage()
        _ = appendAll(["a", "b", "c", "d"], to: &document, storage: storage)

        let mutation = document.apply([.removedTail([LineID(2), LineID(3)])], to: storage, wallNow: Date())

        #expect(mutation.didRemoveTail)
        #expect(storage.string == "a\nb")
        #expect(document.renderedLineSpans.map(\.utf16Length) == [2, 1])
        #expect(document.recentLines.count == 2)

        // Appending afterwards re-adds the separator to the new last line.
        _ = document.apply([.appended(line(4, "e"))], to: storage, wallNow: Date())
        #expect(storage.string == "a\nb\ne")
    }

    @Test("Removing an ID that isn't the tail changes nothing")
    func removeTailMismatch() {
        var document = makeDocument()
        let storage = NSTextStorage()
        _ = appendAll(["a", "b"], to: &document, storage: storage)

        _ = document.apply([.removedTail([LineID(0)])], to: storage, wallNow: Date())
        #expect(storage.string == "a\nb")
        #expect(document.lineCount == 2)
    }

    @Test("The live tail keeps at least 50 lines and drops its final newline")
    func tailBuffer() {
        var document = makeDocument()
        document.retainTail(lineCount: 10)
        #expect(document.tailRetained == 50)

        let storage = NSTextStorage()
        _ = appendAll((0..<60).map { "line \($0)" }, to: &document, storage: storage)
        #expect(document.recentLines.count == 50)
        let tail = document.tailContent().string
        #expect(tail.hasPrefix("line 10\n"))
        #expect(tail.hasSuffix("line 59"))

        document.retainTail(lineCount: 80)
        #expect(document.tailRetained == 80)
    }

    @Test("Reset forgets every rendered line and takes the new limit")
    func reset() {
        var document = makeDocument(evictionBatch: 10)
        let storage = NSTextStorage()
        _ = appendAll(["a", "b"], to: &document, storage: storage)
        _ = document.apply([.evicted(LineID(0))], to: storage, wallNow: Date())

        document.reset(limit: .unlimited)
        #expect(document.lineCount == 0)
        #expect(document.recentLines.isEmpty)
        #expect(document.evictionBacklog == 0)
        #expect(document.configuredLimit == .unlimited)
    }

    @Test("Arrival latency is the oldest appended line's age")
    func arrivalLatency() {
        var document = makeDocument()
        let storage = NSTextStorage()
        let now = Date()
        let events: [ScrollbackEvent] = [
            .appended(Line(id: LineID(0), timestamp: now.addingTimeInterval(-0.5), text: "old")),
            .appended(Line(id: LineID(1), timestamp: now.addingTimeInterval(-0.1), text: "new"))
        ]
        let mutation = document.apply(events, to: storage, wallNow: now)
        #expect(abs(mutation.maxArrivalLatency - 0.5) < 0.001)
    }
}

/// Holding part of the scrollback (D-148).
@Suite("RenderedDocument — the newest lines, and older ones on demand")
struct RenderedDocumentWindowTests {
    private let storage = NSTextStorage()

    private func document(_ ids: Range<UInt64>, evictionBatch: Int = 1000) -> RenderedDocument {
        var document = RenderedDocument(builder: AttributedStringBuilder(
            palette: .xtermDefault,
            font: .monospacedSystemFont(ofSize: 13, weight: .regular)
        ))
        document.evictionBatch = evictionBatch
        document.renderSnapshot(lines(ids), into: storage)
        return document
    }

    private func lines(_ ids: Range<UInt64>) -> [Line] {
        ids.map { Line(id: LineID($0), text: "line \($0)") }
    }

    private func text(_ ids: Range<UInt64>) -> String {
        ids.map { "line \($0)" }.joined(separator: "\n")
    }

    /// The spans must add up to the text, or every later edit lands wrong.
    private func expectConsistent(_ document: RenderedDocument, _ ids: Range<UInt64>) {
        #expect(storage.string == text(ids))
        #expect(document.renderedLineSpans.map(\.id) == ids.map { LineID($0) })
        #expect(document.renderedLineSpans.reduce(0) { $0 + $1.utf16Length } == storage.length)
    }

    @Test("Trimming keeps the newest lines, and appends carry on")
    func trim() {
        var document = document(0..<10)
        #expect(document.trim(toNewest: 4, in: storage).lines == 6)
        expectConsistent(document, 6..<10)
        #expect(document.trim(toNewest: 4, in: storage).lines == 0)
        _ = document.apply(lines(10..<12).map { .appended($0) }, to: storage, wallNow: Date())
        expectConsistent(document, 6..<12)
    }

    @Test("Older lines go back on top, leaving the document as if all were rendered")
    func prepend() {
        var document = document(0..<10)
        document.trim(toNewest: 3, in: storage)
        let before = storage.length
        #expect(document.prepend(lines(2..<7), to: storage) == storage.length - before)
        expectConsistent(document, 2..<10)
        // Lines it already holds are not doubled.
        #expect(document.prepend(lines(0..<4), to: storage) > 0)
        expectConsistent(document, 0..<10)
    }

    @Test("The store evicting lines that aren't rendered changes nothing")
    func evictionBelowWindow() {
        var document = document(0..<10, evictionBatch: 2)
        document.trim(toNewest: 4, in: storage)
        _ = document.apply((0..<6).map { .evicted(LineID($0)) }, to: storage, wallNow: Date())
        #expect(document.evictionBacklog == 0)
        expectConsistent(document, 6..<10)
        // Eviction catching up with the window trims as before.
        _ = document.apply([.evicted(LineID(6)), .evicted(LineID(7))], to: storage, wallNow: Date())
        expectConsistent(document, 8..<10)
    }

    @Test("A page fetched before its lines were evicted doesn't bring them back")
    func latePage() {
        var document = document(0..<10)
        document.trim(toNewest: 4, in: storage)
        _ = document.apply([.evicted(LineID(0)), .evicted(LineID(1))], to: storage, wallNow: Date())
        document.prepend(lines(0..<6), to: storage)
        expectConsistent(document, 2..<10)
        // And the evictions that follow line up with what's rendered.
        _ = document.apply(
            [.limitChanged(.limited(5), evicted: (2..<5).map { LineID($0) })], to: storage, wallNow: Date()
        )
        expectConsistent(document, 5..<10)
    }

    @Test("Trimming away lines still waiting to be evicted forgets them")
    func trimPastBacklog() {
        var document = document(0..<10)
        _ = document.apply((0..<3).map { .evicted(LineID($0)) }, to: storage, wallNow: Date())
        #expect(document.evictionBacklog == 3)
        document.trim(toNewest: 8, in: storage)
        #expect(document.evictionBacklog == 1)
        document.trim(toNewest: 5, in: storage)
        #expect(document.evictionBacklog == 0)
    }
}
