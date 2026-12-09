import Foundation
import MudCore
@testable import MudOutputCore
import Testing

@Suite("RenderedLineIndex")
struct RenderedLineIndexTests {
    /// "a\n", "bb\n", "ccc": starts at 0, 2, 5.
    private let spans = [
        RenderedLineSpan(id: LineID(10), utf16Length: 2),
        RenderedLineSpan(id: LineID(11), utf16Length: 3),
        RenderedLineSpan(id: LineID(12), utf16Length: 3)
    ]

    @Test("An offset maps to the line containing it, at line boundaries too")
    func lineAtOffset() {
        #expect(RenderedLineIndex.line(at: 0, in: spans)?.line.id == LineID(10))
        #expect(RenderedLineIndex.line(at: 1, in: spans)?.line.id == LineID(10))
        #expect(RenderedLineIndex.line(at: 2, in: spans)?.line.id == LineID(11))
        #expect(RenderedLineIndex.line(at: 2, in: spans)?.startUTF16 == 2)
        #expect(RenderedLineIndex.line(at: 7, in: spans)?.startUTF16 == 5)
    }

    @Test("Past the end is the last line; no lines is nil")
    func lineAtOffsetEdges() {
        let past = RenderedLineIndex.line(at: 100, in: spans)
        #expect(past?.line.id == LineID(12))
        #expect(past?.startUTF16 == 5)
        #expect(RenderedLineIndex.line(at: 0, in: []) == nil)
    }

    @Test("A line ID maps to its start offset; an unknown ID to nil")
    func lineWithID() {
        #expect(RenderedLineIndex.line(with: LineID(12), in: spans)?.startUTF16 == 5)
        #expect(RenderedLineIndex.line(with: LineID(99), in: spans) == nil)
    }

    @Test("Restoring an anchor on a surviving line keeps its offset")
    func restoreSurvivor() {
        let anchor = OutputViewportAnchor(
            lineID: LineID(11),
            utf16OffsetInLine: 1,
            viewportOffsetFromLineTop: 4
        )
        let target = RenderedLineIndex.restoreOffset(for: anchor, in: spans)
        #expect(target?.characterOffset == 3)
        #expect(target?.survived == true)
    }

    @Test("An evicted anchor falls back to the first line, clamped")
    func restoreEvicted() {
        let anchor = OutputViewportAnchor(
            lineID: LineID(1),
            utf16OffsetInLine: 9,
            viewportOffsetFromLineTop: 0
        )
        let target = RenderedLineIndex.restoreOffset(for: anchor, in: spans)
        #expect(target?.characterOffset == 1)
        #expect(target?.survived == false)
    }

    @Test("An in-line offset past the line's end is clamped to its last character")
    func restoreClamped() {
        let anchor = OutputViewportAnchor(
            lineID: LineID(12),
            utf16OffsetInLine: 50,
            viewportOffsetFromLineTop: 0
        )
        #expect(RenderedLineIndex.restoreOffset(for: anchor, in: spans)?
            .characterOffset == 7)
        #expect(RenderedLineIndex.restoreOffset(for: anchor, in: []) == nil)
    }
}
