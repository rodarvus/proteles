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
    /// transaction, batching eviction trims (#65). This class adds following
    /// the bottom, holding the reader's place, and deciding how much of the
    /// scrollback is laid out.
    ///
    /// While it follows the bottom it renders only the newest
    /// ``windowLines`` (D-148): TextKit gets slow with the document's length,
    /// and past 2,000 lines re-estimates its height on every new line, which
    /// showed as flashes of old text. Scrolling back loads older lines a page
    /// at a time (`OutputRenderer+History.swift`).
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

        /// How many of the newest lines stay rendered while following.
        public var windowLines = 1000
        /// How many more may gather before they're trimmed, in one edit.
        /// Together they stay under the 1,600 lines where updates slowed
        /// down on the user's iPad.
        public var windowSlack = 400
        /// How many older lines each step of scrolling back loads.
        public var historyPage = 500
        /// A page of older lines is on its way.
        var isLoadingHistory = false

        weak var textView: MudOutputTextView?
        var document: RenderedDocument
        private let feed: OutputFeed
        private let palette: ColorPalette
        private var font: UIFont
        /// The width the welcome picture is fitted to (#127).
        private var fittedWidth: CGFloat = 0
        /// The store last attached, for re-rendering at a new font size.
        var store: ScrollbackStore?

        public init(
            textView: MudOutputTextView,
            palette: ColorPalette = .xtermDefault,
            font: UIFont,
            frameInterval: Duration = .milliseconds(16)
        ) {
            self.textView = textView
            self.palette = palette
            self.font = font
            textView.font = font
            textView.backgroundColor = UIColor(palette.defaultBackground)
            document = RenderedDocument(builder: AttributedStringBuilder(palette: palette, font: font))
            feed = OutputFeed(frameInterval: frameInterval)
            textView.renderedLineSpans = { [weak self] in
                self?.document.renderedLineSpans ?? []
            }
            textView.onNearTop = { [weak self] in self?.loadHistory() }
        }

        /// Render the store's newest lines, then follow its events. Safe to
        /// call again: each call starts from an empty view. `keeping` is a line
        /// that must be rendered too, with a page above it.
        ///
        /// `async` so the subscription exists before this returns; events the
        /// store yields meanwhile wait in the stream, so none are missed and
        /// the eviction order stays in step with the store's.
        public func attach(to store: ScrollbackStore, keeping kept: LineID? = nil) async {
            self.store = store
            detach()
            textView?.textStorage.setAttributedString(NSAttributedString())
            feed.clear()
            let (snapshot, stream) = await store.eventsWithSnapshot()
            let limit = await store.limit
            document.reset(limit: limit)
            fitToWidth()
            isLoadingHistory = false
            if let textView, !snapshot.isEmpty {
                var count = windowLines
                if let kept, let index = snapshot.firstIndex(where: { $0.id >= kept }) {
                    count = max(count, snapshot.count - index + historyPage)
                }
                let shown = Array(snapshot.suffix(count))
                document.renderSnapshot(shown, into: textView.textStorage)
                textView.invalidateLineElements()
                textView.followChangeReason = "re-render"
                textView.followsBottom = true
                textView.scrollToBottom()
                onNote?("output: rendered \(shown.count) of \(snapshot.count) lines afresh")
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
            self.font = font
            fittedWidth = 0
            document = RenderedDocument(builder: AttributedStringBuilder(palette: palette, font: font))
            document.evictionBatch = batch
            await attach(to: store, keeping: anchor?.lineID)
            if let anchor {
                textView.followChangeReason = "font size"
                textView.followsBottom = false
                textView.restore(anchor, spans: document.renderedLineSpans)
            }
        }

        /// Fit the lines that ask for it to the view, or to its window's short
        /// side when that's narrower, so a picture drawn in landscape still
        /// fits once the phone is turned. One comparison per frame.
        private func fitToWidth() {
            guard let textView else { return }
            let window = textView.window?.bounds.size
            let shortSide = window.map { min($0.width, $0.height) } ?? .infinity
            let insets = textView.textContainerInset.left + textView.textContainerInset.right
            let width = min(textView.bounds.width, shortSide) - insets
            guard width > 0, width != fittedWidth else { return }
            fittedWidth = width
            document.builder = AttributedStringBuilder(palette: palette, font: font, fittedWidth: width)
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
            // Holding a selection pauses following, like scrolling up does.
            let follows = textView.followsBottom && textView.selectedRange.length == 0
            // Back at the bottom after reading history: let go of it.
            let isOverWindow = follows && document.lineCount > windowLines + windowSlack
            guard !events.isEmpty || isOverWindow else { return }
            let start = ContinuousClock.now
            fitToWidth()
            let willTrim = document.willTrim(applying: events)
            let spansBeforeTrim = willTrim ? document.renderedLineSpans : []
            let anchor = willTrim && !follows ? textView.captureAnchor(spans: spansBeforeTrim) : nil

            // One transaction with the window's trim, so the text is laid out
            // once.
            textView.textStorage.beginEditing()
            let mutation = document.apply(events, to: textView.textStorage, wallNow: Date())
            let leftWindow = follows && document.lineCount > windowLines + windowSlack
                ? document.trim(toNewest: windowLines, in: textView.textStorage).lines : 0
            textView.textStorage.endEditing()
            textView.invalidateLineElements()
            if mutation.trimmedLines > 0 {
                let trimmed = spansBeforeTrim.prefix(mutation.trimmedLines).reduce(0) { $0 + $1.utf16Length }
                textView.shiftSelection(afterTrimming: trimmed)
            }
            let changed = mutation.didAppend || mutation.didRemoveTail
                || mutation.trimmedLines > 0 || leftWindow > 0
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
