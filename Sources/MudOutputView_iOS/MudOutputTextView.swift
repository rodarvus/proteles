#if os(iOS)
    import MudOutputCore
    import UIKit

    /// The game output's text view: a read-only TextKit 2 `UITextView` that
    /// ``OutputRenderer`` fills, and that exposes one accessibility element per
    /// rendered line (D-120, #105) instead of one opaque block of text.
    ///
    /// Never touch `layoutManager` on this view: doing so makes UIKit fall back
    /// to TextKit 1 for its lifetime.
    public final class MudOutputTextView: UITextView, UITextViewDelegate {
        /// The rendered lines, in document order; set by ``OutputRenderer``.
        var renderedLineSpans: () -> [RenderedLineSpan] = { [] }

        /// Called with the command of a tapped `proteles-cmd:` link (I3).
        public var onCommand: ((String) -> Void)?

        /// Whether the view keeps the newest line in sight. While set, new
        /// output and size changes (the keyboard, rotation) pin the view to
        /// the bottom.
        ///
        /// Only the reader decides it: a drag clears it as it begins, and
        /// it's set again if the drag, or the flick it starts, comes to rest
        /// at the bottom. A send or the ⤓ button sets it too
        /// (``returnToNewest(reason:)``). Scrolls in between don't count:
        /// during a flick, UIKit and TextKit move the view themselves (seen
        /// in the Simulator: a jump to the bottom on each new line, then the
        /// flick pulling it back), and reading those as the reader's turned
        /// following on and off and left it off.
        var followsBottom = true {
            didSet {
                guard oldValue != followsBottom else { return }
                noteFollowChange(reason: followChangeReason)
                followChangeReason = "set"
                onFollowingChange?(followsBottom)
            }
        }

        /// Told when ``followsBottom`` changes (the ⤓ button shows while it's
        /// off).
        public var onFollowingChange: ((Bool) -> Void)?

        /// Called while the reader is scrolled back within a few screens of
        /// the first rendered line, so older ones can be loaded (D-148).
        var onNearTop: (() -> Void)?
        /// How many screens above the visible area count as near.
        private static let nearTopScreens: CGFloat = 3

        /// Why the next change to ``followsBottom`` happens, for its
        /// diagnostic note; set just before the change.
        var followChangeReason = "set"
        /// The frame-by-frame re-check after a scroll to the bottom.
        private var settleTask: Task<Void, Never>?

        /// Within this many points of the bottom, a reader's scroll counts as
        /// being at the bottom.
        var followThreshold: CGFloat = 32

        private var lastLayoutSize = CGSize.zero

        /// The per-line elements, built on the first accessibility query after
        /// a change and kept until the next one. The render loop never builds
        /// them, so they cost nothing while no assistive technology asks.
        private var cachedLineElements: [OutputLineElement]?

        // MARK: Diagnostics (`MudOutputTextView+Diagnostics.swift`)

        /// Transcript notes about scrolling and blank frames; set by
        /// ``MudOutputView`` to the same sink as the renderer's notes.
        var onDiagnostic: ((String) -> Void)?
        /// True while the view moves itself (to the bottom, or back to the
        /// reader's place after a trim), so those scrolls aren't read as
        /// the reader's.
        var isScrollingItself = false
        /// When the visible area was first seen with no laid-out text.
        var blankSince: ContinuousClock.Instant?
        /// The frame-by-frame watch for the end of a blank stretch.
        var blankWatch: Task<Void, Never>?
        /// The last note about a scroll the view doesn't treat as the
        /// reader's, to keep those to one a second.
        var lastUntrackedScrollNote: ContinuousClock.Instant?

        /// The offset at the last scroll callback, to tell a gesture's own
        /// movement from a jump.
        private var lastScrollOffset: CGFloat = 0
        /// The content height when the reader's current gesture last pushed
        /// against the end; nil if it hasn't.
        private var contentHeightAtEnd: CGFloat?

        public init() {
            super.init(frame: .zero, textContainer: nil)
            isEditable = false
            // Selection, copy and links (I3). Links keep the builder's own
            // styling (underlined, in the line's colour), not the system blue.
            isSelectable = true
            linkTextAttributes = [:]
            alwaysBounceVertical = true
            showsHorizontalScrollIndicator = false
            textContainerInset = UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
            textContainer.lineFragmentPadding = 0
            textContainer.widthTracksTextView = true
            dataDetectorTypes = []
            accessibilityIdentifier = "mud-output"
            accessibilityLabel = "Game output"
            delegate = self
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        // MARK: - Following the bottom

        override public func layoutSubviews() {
            super.layoutSubviews()
            keepBottomAfterResize()
        }

        /// UIKit doesn't always lay the view out again after resizing it:
        /// coming back from another app, the keyboard shrinks it with no
        /// `layoutSubviews`, which left a quiet session's newest lines hidden
        /// under the keyboard (seen in the Simulator, 2026-12-26).
        override public var frame: CGRect {
            didSet { keepBottomAfterResize() }
        }

        override public var bounds: CGRect {
            didSet { keepBottomAfterResize() }
        }

        /// The view changed size: put the newest line back at its bottom, if
        /// it's following.
        private func keepBottomAfterResize() {
            guard bounds.size != lastLayoutSize else { return }
            lastLayoutSize = bounds.size
            if followsBottom {
                // After this layout pass: scrolling inside it would re-enter it.
                // Checked again then: the reader may have scrolled up meanwhile.
                Task { @MainActor [weak self] in
                    guard let self, followsBottom else { return }
                    scrollToBottom()
                }
            }
        }

        public func scrollViewDidScroll(_: UIScrollView) {
            checkForBlankViewport()
            let inGesture = isTracking || isDragging || isDecelerating
            if !inGesture, !isScrollingItself { noteUntrackedScroll() }
            if inGesture, !isScrollingItself { trackGestureAgainstEnd() }
            lastScrollOffset = contentOffset.y
            if !followsBottom, contentOffset.y < bounds.height * Self.nearTopScreens { onNearTop?() }
        }

        /// Older lines went in above the reader and the view moved down past
        /// them: what the current gesture was measured against no longer holds.
        func contentGrewAtTop() {
            contentHeightAtEnd = nil
            lastScrollOffset = contentOffset.y
        }

        /// Remember when the reader's gesture reaches the end. A move of more
        /// than a screen in one frame isn't the gesture's own (UIKit jumped
        /// the view), so it doesn't count.
        private func trackGestureAgainstEnd() {
            let jump = contentOffset.y - lastScrollOffset
            if abs(jump) > bounds.height {
                noteGestureJump(by: jump)
                return
            }
            let endOffset = contentSize.height - bounds.height + adjustedContentInset.bottom
            if contentOffset.y >= endOffset - 1 { contentHeightAtEnd = contentSize.height }
        }

        /// The reader took hold: stop pinning, so new lines don't pull the
        /// view out from under the finger.
        public func scrollViewWillBeginDragging(_: UIScrollView) {
            contentHeightAtEnd = nil
            lastScrollOffset = contentOffset.y
            followChangeReason = "drag began"
            followsBottom = false
        }

        public func scrollViewDidEndDragging(_: UIScrollView, willDecelerate decelerate: Bool) {
            guard !decelerate else { return }
            noteScrollEnded(by: "drag")
            followIfAtBottom(reason: "drag ended")
        }

        public func scrollViewDidEndDecelerating(_: UIScrollView) {
            noteScrollEnded(by: "flick")
            followIfAtBottom(reason: "flick ended")
        }

        /// A tap on the status bar scrolls to the top; that's reading back.
        public func scrollViewDidScrollToTop(_: UIScrollView) {
            followChangeReason = "scrolled to top"
            followsBottom = false
        }

        /// The reader's scroll came to rest: follow again if it rests at the
        /// bottom, and close the gap to the last line exactly.
        ///
        /// "At the bottom" also covers a gesture that pushed against the end
        /// and then fell short only by the lines that arrived since: a flick
        /// at the bottom bounces back to where the end *was* (seen in the
        /// Simulator, 2–5 lines short with a line every 250 ms).
        private func followIfAtBottom(reason: String) {
            guard isNearBottom || shortOnlyByNewLines else { return }
            followChangeReason = reason
            followsBottom = true
            scrollToBottom()
        }

        /// Whether the gesture reached the end and the view now falls short of
        /// it by no more than the content that arrived since.
        private var shortOnlyByNewLines: Bool {
            guard let heightAtEnd = contentHeightAtEnd else { return false }
            let endOffset = contentSize.height - bounds.height + adjustedContentInset.bottom
            let shortfall = endOffset - contentOffset.y
            return shortfall <= contentSize.height - heightAtEnd + followThreshold
        }

        /// Back to the newest line, following: a command sent, or the ⤓
        /// button.
        public func returnToNewest(reason: String) {
            followChangeReason = reason
            followsBottom = true
            scrollToBottom()
        }

        /// Whether the visible area reaches within ``followThreshold`` of the
        /// bottom of the content.
        var isNearBottom: Bool {
            let insets = adjustedContentInset
            let visibleHeight = bounds.height - insets.top - insets.bottom
            if contentSize.height <= visibleHeight { return true }
            let bottomOffset = contentSize.height - visibleHeight - insets.top
            return contentOffset.y >= bottomOffset - followThreshold
        }

        /// Put the last line at the bottom of the view.
        ///
        /// Positioned from the last line's laid-out frame, not from
        /// `contentSize`: TextKit 2 estimates the height of text it hasn't
        /// laid out, and after a burst that estimate shrinks, so scrolling to
        /// the estimated end overshoots past the real one (seen in the
        /// Simulator: the last line alone at the top of an empty view; the
        /// macOS view's tail reconciler exists for the same reason, #65).
        /// Re-checks follow a frame apart until the position holds for two
        /// frames, as the tail's layout and the view's content size settle.
        func scrollToBottom(settling: Bool = true) {
            moveToBottom()
            guard settling else { return }
            settleTask?.cancel()
            settleTask = Task { @MainActor [weak self] in
                // Each pass lays out more of the tail, which can move the last
                // line again (a restored scrollback, or the keyboard animating
                // the view's height). Re-check a frame apart until it holds
                // for two frames running.
                var steady = 0
                for _ in 0..<Self.settlePasses {
                    try? await Task.sleep(for: .milliseconds(16))
                    guard let self, !Task.isCancelled, followsBottom else { return }
                    steady = moveToBottom() ? 0 : steady + 1
                    if steady >= 2 { return }
                }
            }
        }

        /// How many frames ``scrollToBottom(settling:)`` keeps re-checking.
        static let settlePasses = 8

        /// Scroll so the last line sits at the bottom. Returns whether the
        /// view moved.
        @discardableResult
        private func moveToBottom() -> Bool {
            guard textStorage.length > 0, let layoutManager = textLayoutManager else { return false }
            // Bring the content size up to date with the text first: just
            // after a large insert it still describes the old text.
            layoutIfNeeded()
            let end = layoutManager.documentRange.endLocation
            var lastLineBottom: CGFloat?
            layoutManager.enumerateTextLayoutFragments(from: end, options: [.reverse, .ensuresLayout]) {
                lastLineBottom = $0.layoutFragmentFrame.maxY
                return false
            }
            guard let lastLineBottom else { return false }
            let visibleHeight = bounds.height - adjustedContentInset.bottom
            let target = lastLineBottom + textContainerInset.top + textContainerInset.bottom - visibleHeight
            // Never past the content as the view currently sizes it. Just
            // after a large restore the size can still be stale (tiny); an
            // offset beyond it gets clamped by UIKit later without the
            // visible lines being laid out, leaving the view blank until the
            // reader scrolls (the I3 build did this at launch, in the
            // Simulator). The next pass moves on once the size catches up.
            let offset = max(-adjustedContentInset.top, min(target, contentSize.height - visibleHeight))
            guard abs(contentOffset.y - offset) > 0.5 else { return false }
            isScrollingItself = true
            setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: false)
            isScrollingItself = false
            return true
        }

        /// Drop the cached line elements; the storage changed.
        func invalidateLineElements() {
            cachedLineElements = nil
        }

        /// The layout rect of `range` in this view's coordinates, or `.null`
        /// if the range is outside the document.
        func layoutRect(for range: NSRange) -> CGRect {
            guard
                let layoutManager = textLayoutManager,
                let content = layoutManager.textContentManager,
                let start = content.location(content.documentRange.location, offsetBy: range.location),
                let end = content.location(start, offsetBy: range.length),
                let textRange = NSTextRange(location: start, end: end)
            else { return .null }
            layoutManager.ensureLayout(for: textRange)
            var rect = CGRect.null
            layoutManager.enumerateTextSegments(
                in: textRange,
                type: .standard,
                options: []
            ) { _, frame, _, _ in
                rect = rect.union(frame)
                return true
            }
            guard !rect.isNull else { return .null }
            return rect.offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
        }

        // MARK: - Accessibility

        override public var isAccessibilityElement: Bool {
            get { false }
            set { _ = newValue }
        }

        override public var accessibilityElements: [Any]? {
            get { lineElements() }
            set { _ = newValue }
        }

        private func lineElements() -> [OutputLineElement] {
            if let cachedLineElements { return cachedLineElements }
            let entries = OutputLineAccessibility.entries(
                spans: renderedLineSpans(),
                text: textStorage.mutableString
            )
            let elements = entries.map {
                OutputLineElement(container: self, label: $0.label, range: $0.range)
            }
            cachedLineElements = elements
            return elements
        }
    }
#endif
