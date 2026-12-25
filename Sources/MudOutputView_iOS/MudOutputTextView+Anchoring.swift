#if os(iOS)
    import MudOutputCore
    import UIKit

    /// Keeping the reader's place (I3, #97): the geometry half of the anchor
    /// macOS uses. ``RenderedLineIndex`` (MudOutputCore) maps between document
    /// offsets and rendered lines; this finds which character is at the top of
    /// the view, and where a character now is, with TextKit 2.
    extension MudOutputTextView {
        /// The top of the visible area, in text-container coordinates.
        private var visibleTopInContainer: CGFloat {
            contentOffset.y + adjustedContentInset.top - textContainerInset.top
        }

        /// The line at the top of the view, the character within it, and how
        /// far the view's top sits below that line's top; nil when empty.
        func captureAnchor(spans: [RenderedLineSpan]) -> OutputViewportAnchor? {
            guard
                let layoutManager = textLayoutManager,
                let content = layoutManager.textContentManager
            else { return nil }
            let top = max(0, visibleTopInContainer)
            guard let fragment = layoutManager.textLayoutFragment(for: CGPoint(x: 0, y: top)) else {
                return nil
            }
            let offset = content.offset(
                from: content.documentRange.location,
                to: fragment.rangeInElement.location
            )
            guard let hit = RenderedLineIndex.line(at: offset, in: spans) else { return nil }
            return OutputViewportAnchor(
                lineID: hit.line.id,
                utf16OffsetInLine: offset - hit.startUTF16,
                viewportOffsetFromLineTop: top - fragment.layoutFragmentFrame.minY
            )
        }

        /// Scroll so `anchor`'s character sits where it was. Returns whether
        /// its own line was still there (false: clamped to the first line).
        @discardableResult
        func restore(_ anchor: OutputViewportAnchor, spans: [RenderedLineSpan]) -> Bool {
            guard
                let target = RenderedLineIndex.restoreOffset(for: anchor, in: spans),
                let layoutManager = textLayoutManager,
                let content = layoutManager.textContentManager,
                let location = content.location(
                    content.documentRange.location,
                    offsetBy: target.characterOffset
                )
            else { return false }
            layoutIfNeeded()
            layoutManager.ensureLayout(for: NSTextRange(location: location))
            guard let fragment = layoutManager.textLayoutFragment(for: location) else { return false }
            let wanted = fragment.layoutFragmentFrame.minY + anchor.viewportOffsetFromLineTop
                + textContainerInset.top - adjustedContentInset.top
            let lowest = -adjustedContentInset.top
            let highest = max(lowest, contentSize.height - bounds.height + adjustedContentInset.bottom)
            let offset = CGPoint(x: contentOffset.x, y: min(max(lowest, wanted), highest))
            isScrollingItself = true
            if isDecelerating {
                // `setContentOffset` would end the reader's flick here; moving
                // the bounds carries it on from the new place.
                bounds.origin = offset
            } else {
                setContentOffset(offset, animated: false)
            }
            isScrollingItself = false
            return target.survived
        }

        /// After `trimmed` UTF-16 units left the top of the storage: move the
        /// selection up by as much, or drop it if the trim cut into it (it
        /// would otherwise point at different text).
        func shiftSelection(afterTrimming trimmed: Int) {
            let selection = selectedRange
            guard selection.length > 0, trimmed > 0 else { return }
            if selection.location < trimmed {
                selectedTextRange = nil
            } else {
                selectedRange = NSRange(location: selection.location - trimmed, length: selection.length)
            }
        }

        /// After `inserted` UTF-16 units went in at the top: move the selection
        /// down by as much.
        func shiftSelection(afterInserting inserted: Int) {
            let selection = selectedRange
            guard selection.length > 0, inserted > 0 else { return }
            selectedRange = NSRange(location: selection.location + inserted, length: selection.length)
        }

        /// The document offset of the first character at the top of the view
        /// (for tests and diagnostics).
        func topVisibleOffset() -> Int? {
            guard
                let layoutManager = textLayoutManager,
                let content = layoutManager.textContentManager,
                let fragment = layoutManager.textLayoutFragment(
                    for: CGPoint(x: 0, y: max(0, visibleTopInContainer))
                )
            else { return nil }
            return content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        }
    }
#endif
