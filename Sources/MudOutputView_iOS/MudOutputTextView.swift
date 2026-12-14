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

        /// Whether the view keeps the newest line in sight. The reader's own
        /// scrolling sets it: scrolling up clears it, scrolling back to the
        /// bottom sets it again. While set, new output and size changes (the
        /// keyboard, rotation) pin the view to the bottom.
        var followsBottom = true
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
            // Only the reader's scrolling changes the mode; the view's own
            // scrolls to the bottom must not.
            guard isTracking || isDragging || isDecelerating else { return }
            followsBottom = isNearBottom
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
            setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: false)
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
