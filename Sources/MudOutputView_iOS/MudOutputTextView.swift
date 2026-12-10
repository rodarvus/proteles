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

        /// Whether the view keeps the newest line in sight. The reader's own
        /// scrolling sets it: scrolling up clears it, scrolling back to the
        /// bottom sets it again. While set, new output and size changes (the
        /// keyboard, rotation) pin the view to the bottom.
        var followsBottom = true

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
            // Selection and copy arrive with I3.
            isSelectable = false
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
                Task { @MainActor [weak self] in self?.scrollToBottom() }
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

        /// Bring the last character into view.
        func scrollToBottom() {
            let length = textStorage.length
            guard length > 0 else { return }
            scrollRangeToVisible(NSRange(location: length - 1, length: 1))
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
