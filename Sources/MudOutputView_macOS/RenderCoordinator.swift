#if os(macOS)
    import AppKit
    import MudCore
    import MudOutputCore
    import os

    /// Bridges a ``ScrollbackStore`` to an `NSTextView`'s `NSTextStorage`
    /// with **render coalescing** and **eviction propagation**.
    ///
    /// Render coalescing (ARCHITECTURE.md §6.3 / **D-01**) is `OutputFeed`'s:
    /// events accumulate off the main actor and are flushed in a single
    /// `beginEditing` / `endEditing` transaction per frame.
    ///
    /// Eviction propagation is `RenderedDocument`'s: when ``ScrollbackStore``
    /// exceeds its `maxLines` budget and drops the oldest in-memory line, the
    /// corresponding bytes leave the head of `NSTextStorage` (in batches, see
    /// `RenderedDocument.evictionBatch`). Without this, `NSTextStorage` grows
    /// unbounded — the 57 MB-at-2000-lines spike result from Phase 1's D-04
    /// study was almost entirely that.
    ///
    /// Both live in `MudOutputCore` (#108), shared with the iOS view. This
    /// class is the AppKit shell over them: scrolling, anchoring geometry,
    /// the live-tail text view and diagnostics.
    ///
    /// Auto-scroll: if the user was already within
    /// ``autoScrollThreshold`` points of the bottom when a flush starts,
    /// the view jumps to the new bottom after the append. Otherwise scroll
    /// position is preserved so the user can read older lines while new
    /// ones stream in.
    @MainActor
    public final class RenderCoordinator {
        /// Optional callback fired after every flush with that frame's render
        /// telemetry (see ``RenderFrameStats``). Used by perf diagnosis (and the
        /// original validation spike) to measure timing without coupling to a
        /// logging framework.
        public var onFrameFlush: ((RenderFrameStats) -> Void)?
        /// Sanitized text-view geometry/state probe for transcript diagnostics.
        public var onHealthSnapshot: ((TextViewHealthSnapshot) -> Void)?

        /// Distance from the bottom (in points) within which auto-scroll
        /// remains engaged.
        public var autoScrollThreshold: CGFloat = 32

        /// Deferred eviction batch size; see `RenderedDocument.evictionBatch`.
        public var evictionBatch: Int {
            get { document.evictionBatch }
            set { document.evictionBatch = newValue }
        }

        private var evictionTrimSequence = 0
        private var lastAnchorOutcome = "none"
        weak var textView: NSTextView?
        var tailReconciliation = TailReconciliationState()
        /// The lines in the main view's storage and how events edit it.
        private var document: RenderedDocument
        /// The coalescing intake and frame ticker.
        private let feed: OutputFeed
        let initialScrollPosition: InitialScrollPosition

        /// Live-tail split (Mudlet-style): a small bottom pane that always shows
        /// the most recent lines while the user scrolls back through history.
        /// The document retains the recent rendered lines and we mirror them
        /// into ``tailTextView`` whenever new output arrives. It deliberately
        /// keeps MORE lines than the pane shows at its default height so the user
        /// can *drag the pane taller* (``SplitOutputContainer``) to read more
        /// combat history without us re-plumbing the buffer — the pane height
        /// clips how many of the retained lines are visible. The pane's
        /// show/hide + size is owned by the view; here we only keep content current.
        private weak var tailTextView: NSTextView?

        public init(
            textView: NSTextView,
            palette: ColorPalette = .xtermDefault,
            initialScrollPosition: InitialScrollPosition = .bottom,
            frameInterval: Duration = .milliseconds(16)
        ) {
            self.textView = textView
            let font = textView.font
                ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            document = RenderedDocument(builder: AttributedStringBuilder(palette: palette, font: font))
            feed = OutputFeed(frameInterval: frameInterval)
            self.initialScrollPosition = initialScrollPosition
        }

        /// Subscribe to a ``ScrollbackStore`` and start the frame ticker.
        /// Safe to call repeatedly: each call detaches any previous binding
        /// first.
        ///
        /// `async` because the subscription must be installed before this
        /// returns — otherwise events yielded by the store while the
        /// internal subscription `Task` is still settling would be missed,
        /// and the coordinator's eviction-FIFO would drift out of sync
        /// with the store's eviction order.
        public func attach(to store: ScrollbackStore) async {
            detach()
            configureInitialScrollMode()
            // Clear any prior rendered state so attach is a full reset and is
            // safe to call on an already-populated view (e.g. a font-size
            // change re-creates the view, but a defensive reset keeps attach
            // idempotent regardless).
            if let storage = textView?.textStorage {
                storage.setAttributedString(NSAttributedString())
            }
            document.reset(limit: document.configuredLimit)
            feed.clear()
            // Atomically grab the resident lines + a live event stream, then
            // render the existing buffer up front — so a freshly (re)created
            // view (e.g. after a font-size change) isn't blank.
            let (snapshot, stream) = await store.eventsWithSnapshot()
            let limit = await store.limit
            document.reset(limit: limit)
            renderSnapshot(snapshot)
            emitHealth(reason: "attach")
            // The feed drains the stream off the main actor (the #42/#65
            // lesson, see `OutputFeed`) and ticks once per frame.
            feed.start(stream: stream) { [weak self] in
                self?.flushPending()
            }
        }

        /// Stop the frame ticker and cancel the store subscription. Safe to
        /// call when already detached.
        public func detach() {
            cancelTailReconciliation(reason: "detach")
            feed.stop()
        }

        /// Wire the live-tail pane: `textView` will mirror the most recent
        /// `lineCount` lines of output. Call once, after construction.
        public func attachTail(textView: NSTextView, lineCount: Int) {
            tailTextView = textView
            // Retain enough lines to fill a dragged-taller pane.
            document.retainTail(lineCount: lineCount)
            refreshTail()
        }

        // MARK: - Private

        /// Render a batch of already-resident lines in one transaction (used on
        /// attach to restore the existing buffer), then position the view.
        private func renderSnapshot(_ lines: [Line]) {
            guard !lines.isEmpty, let textView, let storage = textView.textStorage else { return }
            document.renderSnapshot(lines, into: storage)
            scroll(textView, to: initialScrollPosition)
            refreshTail()
        }

        /// Re-render the live-tail pane from the buffered recent lines. The
        /// lines already carry a trailing newline (so the main view stacks
        /// them); we strip the final one so the tail isn't padded by a blank
        /// row at the bottom.
        private func refreshTail() {
            guard let storage = tailTextView?.textStorage else { return }
            PerformanceProbe.shared.measure(
                "main-output.tail-refresh",
                events: document.recentLines.count,
                thresholdMS: 50
            ) {
                storage.setAttributedString(document.tailContent())
                let tailScrollView = tailTextView?.enclosingScrollView as? PassthroughScrollView
                if let tailScrollView {
                    tailScrollView.scrollToDocumentBottom()
                } else {
                    tailTextView?.scrollToEndOfDocument(nil)
                }
            }
        }

        /// `render-flush` intervals for Instruments (#59 B5): the same window
        /// `RenderFrameStats.flushDuration` measures, visible on the
        /// timeline so flush stacking under burst load is observable on a
        /// live session. Free when nothing is recording.
        private static let signposter = OSSignposter(
            subsystem: "com.proteles", category: "render"
        )

        private func flushPending() {
            guard let textView, let storage = textView.textStorage else { return }
            let toApply = feed.drain()
            guard !toApply.isEmpty else { return }
            let signpostState = Self.signposter.beginInterval("render-flush")
            defer { Self.signposter.endInterval("render-flush", signpostState) }

            let start = ContinuousClock.now
            let followsTail = isFollowingTail(textView)
            let willTrim = document.willTrim(applying: toApply)
            if willTrim {
                evictionTrimSequence += 1
            }
            let reviewAnchor = !followsTail && willTrim
                ? currentViewportAnchor(in: textView)
                : nil
            let reviewOrigin = !followsTail
                ? textView.enclosingScrollView?.contentView.bounds.origin
                : nil
            let mutation = document.apply(toApply, to: storage, wallNow: Date())

            if followsTail {
                let source = mutation.trimmedLines > 0
                    ? "trim"
                    : mutation.didRemoveTail ? "tail-remove" : "append"
                scrollToBottom(textView, source: source)
            } else if mutation.trimmedLines > 0 {
                restoreReviewAnchor(reviewAnchor, in: textView)
            } else if mutation.didAppend || mutation.didRemoveTail {
                restoreReviewOrigin(reviewOrigin, in: textView)
            }
            if mutation.didAppend || mutation.didRemoveTail { refreshTail() }

            finishFlush(
                start: start,
                appendedCount: mutation.appendedCount,
                maxArrivalLatency: mutation.maxArrivalLatency,
                documentUTF16Length: storage.length
            )
            emitHealth(reason: "flush")
        }

        /// Emit the frame telemetry (split from ``flushPending`` for the
        /// function-length budget). The live document size travels with every
        /// frame so a field session proves whether the rendered document
        /// stays capped (#65) — the datum that separates "eviction broken →
        /// unbounded document" from "fixed-size document degrading".
        private func finishFlush(
            start: ContinuousClock.Instant,
            appendedCount: Int,
            maxArrivalLatency: TimeInterval,
            documentUTF16Length: Int
        ) {
            let flushDuration = ContinuousClock.now - start
            // Ends the open burst's span (#82 follow-up): the player waits for
            // the paint, not for the append. No-op outside Full attribution.
            PerformanceProbe.shared.notePainted()
            onFrameFlush?(RenderFrameStats(
                flushDuration: flushDuration,
                appendedLines: appendedCount,
                maxArrivalLatency: maxArrivalLatency,
                documentLines: document.lineCount,
                documentUTF16Length: documentUTF16Length
            ))
        }
    }

    extension RenderCoordinator {
        func currentViewportAnchor(in textView: NSTextView) -> OutputViewportAnchor? {
            TextViewportProbe.captureAnchor(
                in: textView,
                renderedLines: renderedLineSpans
            )
        }

        private func restoreReviewAnchor(
            _ anchor: OutputViewportAnchor?,
            in textView: NSTextView
        ) {
            guard let anchor else {
                lastAnchorOutcome = "trim-\(evictionTrimSequence)-missing"
                return
            }
            let survived = TextViewportProbe.restoreAnchor(
                anchor,
                in: textView,
                renderedLines: renderedLineSpans
            )
            lastAnchorOutcome = "trim-\(evictionTrimSequence)-"
                + (survived ? "restored-\(anchor.lineID.raw)" : "clamped-\(anchor.lineID.raw)")
        }

        private func restoreReviewOrigin(_ origin: CGPoint?, in textView: NSTextView) {
            guard let origin, let scrollView = textView.enclosingScrollView else { return }
            if let outputScrollView = scrollView as? BottomPinnedOutputScrollView {
                outputScrollView.preserveReviewOrigin(origin)
                return
            }
            let maximumY = max(
                0,
                (scrollView.documentView?.frame.height ?? textView.frame.height)
                    - scrollView.contentView.bounds.height
            )
            scrollView.contentView.scroll(to: CGPoint(
                x: origin.x,
                y: min(max(0, origin.y), maximumY)
            ))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        private var renderedLineSpans: [RenderedLineSpan] {
            document.renderedLineSpans
        }

        /// Pin immediately, then let the bounded reconciler confirm that the
        /// TextKit viewport actually reaches the storage end after layout.
        private func scrollToBottom(_ textView: NSTextView, source: String) {
            requestTailReconciliation(in: textView, source: source)
        }

        func emitHealth(reason: String) {
            guard let onHealthSnapshot else { return }
            if let snapshot = healthSnapshot(reason: reason) {
                onHealthSnapshot(snapshot)
            }
            if let tailTextView {
                onHealthSnapshot(TextViewportProbe.healthSnapshot(
                    for: tailTextView,
                    surface: "main-output-tail",
                    reason: reason,
                    context: TextViewportHealthContext(
                        renderedLines: document.recentLines.count,
                        pinnedThreshold: 1,
                        extra: "role live-tail"
                    )
                ))
            }
        }

        private func healthSnapshot(reason: String) -> TextViewHealthSnapshot? {
            guard let textView else { return nil }
            let outputScrollView = textView.enclosingScrollView as? BottomPinnedOutputScrollView
            let mode = outputScrollView?.scrollMode.rawValue ?? "geometry"
            let modeReason = outputScrollView?.scrollModeReason ?? "fallback"
            return TextViewportProbe.healthSnapshot(
                for: textView,
                surface: "main-output",
                reason: reason,
                context: TextViewportHealthContext(
                    renderedLines: document.lineCount,
                    pinnedThreshold: autoScrollThreshold,
                    extra: "backlog \(document.evictionBacklog) tailLines \(document.recentLines.count) "
                        + "limit \(document.configuredLimit.diagnosticLabel) "
                        + "limitChange \(document.lastLimitChangeOutcome) mode \(mode) "
                        + "modeReason \(modeReason) anchor \(lastAnchorOutcome)"
                )
            )
        }

        private func scroll(_ textView: NSTextView, to position: InitialScrollPosition) {
            switch position {
            case .top:
                scrollToTop(textView)
            case .bottom:
                scrollToBottom(textView, source: "snapshot")
            }
        }

        private func scrollToTop(_ textView: NSTextView) {
            guard let scrollView = textView.enclosingScrollView else { return }
            let origin = NSPoint(x: 0, y: 0)
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }

        func isScrolledToBottom(_ textView: NSTextView) -> Bool {
            guard let scrollView = textView.enclosingScrollView else {
                return true
            }
            let contentHeight = scrollView.documentView?.frame.height ?? 0
            let visible = scrollView.contentView.documentVisibleRect
            let distanceFromBottom =
                contentHeight - (visible.origin.y + visible.height)
            return distanceFromBottom < autoScrollThreshold
        }

        func isFollowingTail(_ textView: NSTextView) -> Bool {
            if let scrollView = textView.enclosingScrollView as? BottomPinnedOutputScrollView {
                return scrollView.scrollMode == .followingTail
            }
            return isScrolledToBottom(textView)
        }
    }

#endif
