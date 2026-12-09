import Foundation
import MudCore

/// One rendered line's ID and UTF-16 length in the text storage, in document
/// order (see ``RenderedDocument/renderedLineSpans``).
public struct RenderedLineSpan: Sendable, Equatable {
    public let id: LineID
    public let utf16Length: Int

    public init(id: LineID, utf16Length: Int) {
        self.id = id
        self.utf16Length = utf16Length
    }
}

/// A scroll position expressed in lines rather than points, so it survives
/// edits above it (an eviction trim): the line at the top of the viewport,
/// the character within it, and how far the viewport top sits below that
/// line's top.
public struct OutputViewportAnchor: Sendable, Equatable {
    public let lineID: LineID
    public let utf16OffsetInLine: Int
    public let viewportOffsetFromLineTop: CGFloat

    public init(lineID: LineID, utf16OffsetInLine: Int, viewportOffsetFromLineTop: CGFloat) {
        self.lineID = lineID
        self.utf16OffsetInLine = utf16OffsetInLine
        self.viewportOffsetFromLineTop = viewportOffsetFromLineTop
    }
}

/// The platform-free half of viewport anchoring: mapping between document
/// UTF-16 offsets and rendered lines. Each platform's view finds the top
/// visible character with its own text-layout geometry and hands the offset
/// here (#108).
public enum RenderedLineIndex {
    /// The line containing document offset `characterOffset`, with that
    /// line's start offset. Past the end, the last line.
    public static func line(
        at characterOffset: Int,
        in lines: [RenderedLineSpan]
    ) -> (line: RenderedLineSpan, startUTF16: Int)? {
        var start = 0
        for line in lines {
            let end = start + line.utf16Length
            if characterOffset < end {
                return (line, start)
            }
            start = end
        }
        guard let last = lines.last else { return nil }
        return (last, max(0, start - last.utf16Length))
    }

    /// The line with `id`, with its start offset, or nil if it's no longer
    /// rendered.
    public static func line(
        with id: LineID,
        in lines: [RenderedLineSpan]
    ) -> (line: RenderedLineSpan, startUTF16: Int)? {
        var start = 0
        for line in lines {
            if line.id == id { return (line, start) }
            start += line.utf16Length
        }
        return nil
    }

    /// The document offset to restore `anchor` to: its line if still
    /// rendered (else the first line), and its in-line offset clamped to that
    /// line. `survived` is whether the anchor's own line was found.
    public static func restoreOffset(
        for anchor: OutputViewportAnchor,
        in lines: [RenderedLineSpan]
    ) -> (characterOffset: Int, survived: Bool)? {
        guard let first = lines.first else { return nil }
        let resolved = line(with: anchor.lineID, in: lines) ?? (line: first, startUTF16: 0)
        let clampedOffset = min(
            max(0, anchor.utf16OffsetInLine),
            max(0, resolved.line.utf16Length - 1)
        )
        return (resolved.startUTF16 + clampedOffset, resolved.line.id == anchor.lineID)
    }
}
