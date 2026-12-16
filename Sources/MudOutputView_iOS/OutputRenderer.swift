#if os(iOS)
    import MudCore
    import MudOutputCore
    import UIKit

    /// Binds a ``ScrollbackStore`` to a ``MudOutputTextView``: the iOS
    /// counterpart of the macOS `RenderCoordinator`, first milestone (I1).
    ///
    /// The shared half does the work: `OutputFeed` coalesces the store's
    /// events off the main actor and ticks once per frame (D-01), and
    /// `RenderedDocument` applies each frame to the text storage in one
    /// transaction, batching eviction trims (#65). This class adds only what
    /// I1 needs on top: follow the bottom while the reader is at the bottom,
    /// and tell the text view its line elements are stale.
    ///
    /// Not here yet (I3): holding the reader's place through an eviction trim,
    /// selection, links, and the live tail. While scrolled up, a trim moves
    /// the text under the reader.
    @MainActor
    public final class OutputRenderer {
        /// Per-flush render telemetry (see `RenderFrameStats`).
        public var onFrameFlush: ((RenderFrameStats) -> Void)?

        /// Transcript notes about the view (I3: whether a trim kept the
        /// reader's place).
        public var onNote: ((String) -> Void)?

        /// Deferred eviction batch size; see `RenderedDocument.evictionBatch`.
        public var evictionBatch: Int {
            get { document.evictionBatch }
            set { document.evictionBatch = newValue }
        }

        /// Lines in the text storage, including any evicted but not yet
        /// trimmed.
        public var lineCount: Int {
            document.lineCount
        }

        private weak var textView: MudOutputTextView?
        private var document: RenderedDocument
        private let feed: OutputFeed
        private let palette: ColorPalette
        /// The store last attached, for re-rendering at a new font size.
        private var store: ScrollbackStore?

        public init(
            textView: MudOutputTextView,
            palette: ColorPalette = .xtermDefault,
            font: UIFont,
            frameInterval: Duration = .milliseconds(16)
        ) {
            self.textView = textView
            self.palette = palette
            textView.font = font
            textView.backgroundColor = UIColor(palette.defaultBackground)
            document = RenderedDocument(builder: AttributedStringBuilder(palette: palette, font: font))
            feed = OutputFeed(frameInterval: frameInterval)
            textView.renderedLineSpans = { [weak self] in
                self?.document.renderedLineSpans ?? []
            }
        }

        /// Render the store's resident lines, then follow its events. Safe to
        /// call again: each call starts from an empty view.
        ///
        /// `async` so the subscription exists before this returns; events the
        /// store yields meanwhile wait in the stream, so none are missed and
        /// the eviction order stays in step with the store's.
        public func attach(to store: ScrollbackStore) async {
            self.store = store
            detach()
            textView?.textStorage.setAttributedString(NSAttributedString())
            feed.clear()
            let (snapshot, stream) = await store.eventsWithSnapshot()
            let limit = await store.limit
            document.reset(limit: limit)
            if let textView, !snapshot.isEmpty {
                document.renderSnapshot(snapshot, into: textView.textStorage)
                textView.invalidateLineElements()
                textView.followChangeReason = "re-render"
                textView.followsBottom = true
                textView.scrollToBottom()
                onNote?("output: rendered \(snapshot.count) lines afresh")
            }
            feed.start(stream: stream) { [weak self] in
                self?.flushPending()
            }
        }

        /// Re-render everything at `font` (I3: pinch and the menu sizes),
        /// keeping the line being read in place when scrolled up.
        public func setFont(_ font: UIFont) async {
            guard let textView, let store else { return }
            let anchor = textView.followsBottom ? nil : textView
                .captureAnchor(spans: document.renderedLineSpans)
            let batch = document.evictionBatch
            textView.font = font
            document = RenderedDocument(builder: AttributedStringBuilder(palette: palette, font: font))
            document.evictionBatch = batch
            await attach(to: store)
            if let anchor {
                textView.followChangeReason = "font size"
                textView.followsBottom = false
                textView.restore(anchor, spans: document.renderedLineSpans)
            }
        }

        /// Stop following the store. Safe to call when already detached.
        public func detach() {
            feed.stop()
        }

        /// Apply every event received since the last frame. The frame ticker
        /// calls this; tests call it directly.
        func flushPending() {
            guard let textView else { return }
            let events = feed.drain()
            guard !events.isEmpty else { return }
            let start = ContinuousClock.now
            // Holding a selection pauses following, like scrolling up does.
            let follows = textView.followsBottom && textView.selectedRange.length == 0
            let willTrim = document.willTrim(applying: events)
            let spansBeforeTrim = willTrim ? document.renderedLineSpans : []
            let anchor = willTrim && !follows ? textView.captureAnchor(spans: spansBeforeTrim) : nil

            let mutation = document.apply(events, to: textView.textStorage, wallNow: Date())
            textView.invalidateLineElements()
            if mutation.trimmedLines > 0 {
                let trimmed = spansBeforeTrim.prefix(mutation.trimmedLines).reduce(0) { $0 + $1.utf16Length }
                textView.shiftSelection(afterTrimming: trimmed)
            }
            let changed = mutation.didAppend || mutation.didRemoveTail || mutation.trimmedLines > 0
            if follows, changed {
                textView.scrollToBottom()
            } else if mutation.trimmedLines > 0, let anchor {
                let kept = textView.restore(anchor, spans: document.renderedLineSpans)
                onNote?("output: trimmed \(mutation.trimmedLines) old lines while scrolled up; "
                    + "reading position \(kept ? "restored" : "clamped to the oldest line")")
            }
            PerformanceProbe.shared.notePainted()
            onFrameFlush?(RenderFrameStats(
                flushDuration: ContinuousClock.now - start,
                appendedLines: mutation.appendedCount,
                maxArrivalLatency: mutation.maxArrivalLatency,
                documentLines: document.lineCount,
                documentUTF16Length: textView.textStorage.length
            ))
        }
    }
#endif
