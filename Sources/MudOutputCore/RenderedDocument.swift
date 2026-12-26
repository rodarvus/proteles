import Collections
import Foundation
import MudCore
#if canImport(AppKit)
    import AppKit
#elseif canImport(UIKit)
    import UIKit
#endif

/// The platform-free half of an output view's renderer: which lines are in
/// the `NSTextStorage`, how long each one is, and how scrollback events edit
/// it. `NSTextStorage` is the same class under AppKit and UIKit, so both
/// output views drive their storage through this. Scrolling, anchoring
/// geometry and the live-tail view stay with each platform's coordinator.
///
/// Extracted from `RenderCoordinator` (#108) with no change in behaviour:
/// the same edits, in the same order, under the same `PerformanceProbe`
/// phase names.
public struct RenderedDocument {
    /// Render-side eviction batching (#65 follow-up). The store evicts at
    /// its `maxLines` cap and emits one `.evicted` per line; naively we
    /// deleted that line from the TOP of the `NSTextStorage` on the same
    /// flush. But a delete at offset 0 invalidates TextKit 2's layout for
    /// the entire document, and the `scrollToEndOfDocument` that follows
    /// then estimates the end position over un-laid-out content — landing
    /// thousands of lines off and jumping the view, then crawling back as
    /// layout settles. The field signature is unmistakable: the jumping
    /// begins only after ~45–60 min, i.e. exactly when scrollback fills
    /// the cap and per-flush eviction starts.
    ///
    /// So we DEFER the top-delete: evicted lines stay rendered until
    /// `evictionBatch` of them accumulate, then we trim them in one edit —
    /// turning a per-flush invalidation into one per `evictionBatch` lines.
    /// (Mudlet does exactly this: `TBuffer.mBatchDeleteSize = 1000`.) The
    /// rendered document is bounded at the store's cap + `evictionBatch`.
    public var evictionBatch = 1000

    /// Number of leading ``lineLengths`` entries the store has evicted but
    /// we have not yet deleted from the `NSTextStorage` (see
    /// ``evictionBatch``). The first `evictionBacklog` rendered lines are
    /// logically gone; they're trimmed in one delete once a full batch
    /// accumulates.
    public private(set) var evictionBacklog = 0

    /// The store's configured scrollback limit, as last seen on attach or
    /// in a `.limitChanged` event.
    public private(set) var configuredLimit = ScrollbackLimit.limited(ScrollbackLimit.defaultLineCount)

    /// The last `.limitChanged` outcome, for health snapshots.
    public private(set) var lastLimitChangeOutcome = "none"

    /// How many of the most recent rendered lines the live tail keeps. More
    /// than a default-height tail pane shows, so the pane can be dragged
    /// taller without re-plumbing the buffer.
    public private(set) var tailRetained = 50

    /// The most recent rendered lines, each with its trailing newline, for
    /// the live tail (see ``tailContent()``).
    public private(set) var recentLines: Deque<NSAttributedString> = []

    /// FIFO of `(LineID, utf16Length)` for every line currently in
    /// `NSTextStorage`. On eviction, we pop from the head and delete
    /// exactly that many UTF-16 code units from the front of the
    /// storage — the result is that storage stays bounded by
    /// `ScrollbackStore.maxLines` characters worth of content.
    private var lineLengths: Deque<(id: LineID, utf16Length: Int)> = []

    /// The newest line the store has evicted, as far as we've heard. A page of
    /// older lines fetched before the eviction arrived mustn't bring it back.
    private var newestEvicted: LineID?

    /// Makes the text of each line rendered from now on.
    public var builder: AttributedStringBuilder

    public init(builder: AttributedStringBuilder) {
        self.builder = builder
    }

    /// Lines currently in the storage, including any evicted but not yet
    /// trimmed (see ``evictionBacklog``).
    public var lineCount: Int {
        lineLengths.count
    }

    /// The oldest line in the storage.
    public var firstLineID: LineID? {
        lineLengths.first?.id
    }

    /// Every rendered line's ID and UTF-16 length, in document order, for
    /// anchor capture and restore (``RenderedLineIndex``).
    public var renderedLineSpans: [RenderedLineSpan] {
        lineLengths.map { RenderedLineSpan(id: $0.id, utf16Length: $0.utf16Length) }
    }

    /// Forget everything rendered: the caller has emptied (or is about to
    /// empty) the storage. `limit` is the store's current limit.
    public mutating func reset(limit: ScrollbackLimit) {
        lineLengths.removeAll()
        recentLines.removeAll()
        evictionBacklog = 0
        newestEvicted = nil
        configuredLimit = limit
    }

    /// Keep at least `lineCount` recent lines for the live tail.
    public mutating func retainTail(lineCount: Int) {
        tailRetained = max(50, lineCount)
    }

    /// Whether applying `events` will trim the eviction backlog, so the
    /// caller can capture a scroll anchor before the storage changes.
    public func willTrim(applying events: [ScrollbackEvent]) -> Bool {
        let pendingEvictions = events.lazy.map(\.evictionCount).reduce(0, +)
        let forcedTrim = events.contains(where: \.requiresImmediateEvictionTrim)
        return forcedTrim || evictionBacklog + pendingEvictions >= evictionBatch
    }

    /// Render a batch of already-resident lines in one transaction (used on
    /// attach to restore the existing buffer). Mirrors the append path in
    /// ``apply(_:to:wallNow:)`` but skips eviction handling (the snapshot is,
    /// by definition, within budget).
    public mutating func renderSnapshot(_ lines: [Line], into storage: NSTextStorage) {
        PerformanceProbe.shared.measure(
            "main-output.snapshot",
            events: lines.count,
            thresholdMS: 50
        ) {
            storage.beginEditing()
            for line in lines {
                let attributed = builder.build(line)
                appendRenderedLine(line.id, attributed: attributed, to: storage)
            }
            storage.endEditing()
        }
        if recentLines.count > tailRetained {
            recentLines.removeFirst(recentLines.count - tailRetained)
        }
    }

    /// Apply one frame's scrollback events to `storage` in a single
    /// `beginEditing`/`endEditing` transaction.
    public mutating func apply(
        _ events: [ScrollbackEvent],
        to storage: NSTextStorage,
        wallNow: Date
    ) -> FlushMutation {
        var mutation = FlushMutation()
        PerformanceProbe.shared.measure(
            "main-output.storage-edit",
            events: events.count,
            thresholdMS: 50
        ) {
            storage.beginEditing()
            for event in events {
                apply(event, to: storage, wallNow: wallNow, mutation: &mutation)
            }
            mutation.trimmedLines = trimEvictionBacklog(
                storage,
                force: mutation.forceEvictionTrim
            )
            storage.endEditing()
        }
        if let change = mutation.limitChange {
            lastLimitChangeOutcome = "\(change.label)-evicted-\(change.evicted)"
                + "-trimmed-\(mutation.trimmedLines)"
        }
        return mutation
    }

    // MARK: - Holding part of the scrollback (D-148)

    /// Delete all but the newest `count` lines from the top of `storage`, for
    /// a view that lays out only the newest lines while it follows the bottom.
    /// The store still holds the rest. Returns how many lines and UTF-16 units
    /// went.
    @discardableResult
    public mutating func trim(
        toNewest count: Int, in storage: NSTextStorage
    ) -> (lines: Int, utf16Length: Int) {
        let excess = lineLengths.count - max(0, count)
        guard excess > 0 else { return (0, 0) }
        let length = lineLengths.prefix(excess).reduce(0) { $0 + $1.utf16Length }
        storage.deleteCharacters(in: NSRange(location: 0, length: length))
        lineLengths.removeFirst(excess)
        // Any of them the store had already evicted are gone for good now.
        evictionBacklog = max(0, evictionBacklog - excess)
        return (excess, length)
    }

    /// Render `lines`, the ones just older than ``firstLineID``, at the top of
    /// `storage`, as the reader scrolls back. Lines the store has evicted
    /// since they were fetched are left out. Returns the UTF-16 length added.
    @discardableResult
    public mutating func prepend(_ lines: [Line], to storage: NSTextStorage) -> Int {
        guard let first = lineLengths.first else { return 0 }
        let older = lines.filter { line in
            line.id < first.id && newestEvicted.map { line.id > $0 } ?? true
        }
        guard !older.isEmpty else { return 0 }
        // Each line's newline is the separator before the line after it.
        let text = NSMutableAttributedString()
        var lengths: [Int] = []
        for line in older {
            let attributed = builder.build(line)
            text.append(attributed)
            lengths.append(attributed.length)
        }
        storage.insert(text, at: 0)
        for (line, length) in zip(older, lengths).reversed() {
            lineLengths.prepend((id: line.id, utf16Length: length))
        }
        return text.length
    }

    /// The live tail's content: the recent lines joined, without the final
    /// newline, so the tail isn't padded by a blank row at the bottom.
    public func tailContent() -> NSAttributedString {
        let combined = NSMutableAttributedString()
        for line in recentLines {
            combined.append(line)
        }
        if combined.length > 0, combined.mutableString.hasSuffix("\n") {
            combined.deleteCharacters(in: NSRange(location: combined.length - 1, length: 1))
        }
        return combined
    }

    // MARK: - Private

    private mutating func apply(
        _ event: ScrollbackEvent,
        to storage: NSTextStorage,
        wallNow: Date,
        mutation: inout FlushMutation
    ) {
        switch event {
        case .appended(let line):
            let attributed = builder.build(line)
            appendRenderedLine(line.id, attributed: attributed, to: storage)
            if recentLines.count > tailRetained {
                recentLines.removeFirst(recentLines.count - tailRetained)
            }
            mutation.didAppend = true
            mutation.appendedCount += 1
            mutation.maxArrivalLatency = max(
                mutation.maxArrivalLatency,
                wallNow.timeIntervalSince(line.timestamp)
            )
        case .evicted(let id):
            noteEvicted(id)
        case .limitChanged(let limit, let ids):
            configuredLimit = limit
            mutation.limitChange = (limit.diagnosticLabel, ids.count)
            mutation.forceEvictionTrim = true
            for id in ids {
                noteEvicted(id)
            }
        case .removedTail(let ids):
            mutation.didRemoveTail = true
            removeTail(ids, from: storage)
        }
    }

    /// The store dropped `id`. A line this document doesn't hold (it renders
    /// only the newest, ``trim(toNewest:in:)``) needs nothing.
    private mutating func noteEvicted(_ id: LineID) {
        newestEvicted = id
        guard evictionBacklog < lineLengths.count, let first = lineLengths.first, id >= first.id
        else { return }
        assert(
            lineLengths[evictionBacklog].id == id,
            "ScrollbackStore eviction order does not match coordinator FIFO"
        )
        evictionBacklog += 1
    }

    /// Trim the deferred-eviction backlog in a single delete once it
    /// reaches a full ``evictionBatch``, so the layout-invalidating
    /// top-of-document delete happens once per batch rather than once per
    /// flush. Must be called inside the storage's `beginEditing` scope.
    private mutating func trimEvictionBacklog(_ storage: NSTextStorage, force: Bool) -> Int {
        guard evictionBacklog >= evictionBatch || force && evictionBacklog > 0 else { return 0 }
        let trimmedLines = evictionBacklog
        return PerformanceProbe.shared.measure(
            "main-output.eviction-trim",
            events: trimmedLines,
            thresholdMS: 50
        ) {
            var evictBytes = 0
            for index in 0..<trimmedLines {
                evictBytes += lineLengths[index].utf16Length
            }
            storage.deleteCharacters(in: NSRange(location: 0, length: evictBytes))
            lineLengths.removeFirst(trimmedLines)
            evictionBacklog = 0
            return trimmedLines
        }
    }

    /// Remove newest rendered lines after a MUSHclient `DeleteLines` call.
    /// Must be called inside the storage's `beginEditing` scope.
    private mutating func removeTail(_ ids: [LineID], from storage: NSTextStorage) {
        guard !ids.isEmpty else { return }
        for id in ids.reversed() {
            guard let tail = lineLengths.last, tail.id == id else { continue }
            let length = min(tail.utf16Length, storage.length)
            storage.deleteCharacters(in: NSRange(location: storage.length - length, length: length))
            lineLengths.removeLast()
            if !recentLines.isEmpty { recentLines.removeLast() }
            if !lineLengths.isEmpty {
                assert(storage.length > 0 && lineLengths[lineLengths.count - 1].utf16Length > 0)
                storage.deleteCharacters(in: NSRange(location: storage.length - 1, length: 1))
                lineLengths[lineLengths.count - 1].utf16Length -= 1
            }
        }
    }

    /// Encode logical lines with separators between them, never one after
    /// the final line. A terminal separator creates an additional empty
    /// TextKit paragraph, which appears as a wasted output row.
    private mutating func appendRenderedLine(
        _ id: LineID,
        attributed: NSAttributedString,
        to storage: NSTextStorage
    ) {
        assert(attributed.length > 0 && attributed.string.hasSuffix("\n"))
        let contentLength = max(0, attributed.length - 1)
        if !lineLengths.isEmpty {
            let separator = attributed.attributedSubstring(from: NSRange(
                location: attributed.length - 1,
                length: 1
            ))
            storage.append(separator)
            lineLengths[lineLengths.count - 1].utf16Length += 1
        }
        if contentLength > 0 {
            storage.append(attributed.attributedSubstring(from: NSRange(
                location: 0,
                length: contentLength
            )))
        }
        lineLengths.append((id: id, utf16Length: contentLength))
        recentLines.append(attributed)
    }
}

/// What one frame's ``RenderedDocument/apply(_:to:wallNow:)`` did, so the
/// platform coordinator can decide how to scroll and what to report.
public struct FlushMutation {
    public var didAppend = false
    public var didRemoveTail = false
    public var trimmedLines = 0
    public var appendedCount = 0
    public var maxArrivalLatency: TimeInterval = 0
    public var limitChange: (label: String, evicted: Int)?
    public var forceEvictionTrim = false

    public init() {}
}
