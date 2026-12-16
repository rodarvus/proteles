#if os(iOS)
    import Foundation
    import UIKit

    /// Transcript notes about following the bottom and blank frames, the
    /// iOS view's counterpart of the macOS `text-health` notes. They exist to
    /// find why the view sometimes stays detached after the reader scrolls
    /// back to the bottom, and why it sometimes shows a black frame while
    /// scrolling. Every note starts `output:`.
    extension MudOutputTextView {
        /// A blank visible area shorter than this is an ordinary frame of
        /// layout catching up, not worth a note.
        static let blankNoteDelay: Duration = .milliseconds(50)

        /// Where the view is against where the last line really ends.
        ///
        /// `gap` is how far the last laid-out line's bottom sits below the
        /// visible area's bottom: 0 or less means the last line is in view.
        /// `content` is the scroll view's content height, which TextKit 2
        /// estimates for text it hasn't laid out.
        var scrollGeometry: String {
            let insets = adjustedContentInset
            let visibleBottom = contentOffset.y + bounds.height - insets.bottom
            var text = "offset \(Int(contentOffset.y)) view \(Int(bounds.height)) "
                + "content \(Int(contentSize.height)) insets \(Int(insets.top))/\(Int(insets.bottom))"
            if let lastLineBottom = laidOutLastLineBottom {
                let bottom = lastLineBottom + textContainerInset.top
                text += " last-line-bottom \(Int(bottom)) gap \(Int(bottom - visibleBottom))"
            } else {
                text += " last line not laid out"
            }
            return text + " near-bottom \(isNearBottom) follows \(followsBottom) doc \(textStorage.length)u16"
        }

        /// The last line's bottom when TextKit has laid it out; nil when it
        /// only has an estimate. Asks for no layout, so the note doesn't
        /// change what it describes.
        private var laidOutLastLineBottom: CGFloat? {
            guard textStorage.length > 0, let layoutManager = textLayoutManager else { return nil }
            var bottom: CGFloat?
            layoutManager.enumerateTextLayoutFragments(
                from: layoutManager.documentRange.endLocation,
                options: [.reverse]
            ) { fragment in
                if fragment.state == .layoutAvailable { bottom = fragment.layoutFragmentFrame.maxY }
                return false
            }
            return bottom
        }

        // MARK: - Following

        func noteFollowChange(reason: String) {
            onDiagnostic?("output: following \(followsBottom ? "on" : "off") (\(reason)); \(scrollGeometry)")
        }

        /// The reader lifted their finger, or a flick came to rest.
        func noteScrollEnded(by gesture: String) {
            onDiagnostic?("output: scroll ended (\(gesture)); \(scrollGeometry)")
        }

        /// The view moved without a drag or flick and without moving itself:
        /// a trackpad or mouse scroll, or UIKit or TextKit adjusting the
        /// offset. Such scrolls don't change following. One note a second.
        func noteUntrackedScroll() {
            guard onDiagnostic != nil else { return }
            let now = ContinuousClock.now
            if let last = lastUntrackedScrollNote, now - last < .seconds(1) { return }
            lastUntrackedScrollNote = now
            onDiagnostic?(
                "output: moved without a drag or flick (not counted as the reader's); \(scrollGeometry)"
            )
        }

        /// During the reader's gesture the view moved more than a screen in
        /// one frame: UIKit moving it, not the finger.
        func noteGestureJump(by distance: CGFloat) {
            onDiagnostic?(
                "output: jumped \(Int(distance)) pt in one frame during a gesture; \(scrollGeometry)"
            )
        }

        // MARK: - Blank frames

        /// Whether the middle of the visible area has text laid out and in
        /// the range TextKit has drawn. Starts a watch when it hasn't; the
        /// watch notes a blank stretch that lasts past ``blankNoteDelay``.
        func checkForBlankViewport() {
            guard onDiagnostic != nil, blankSince == nil, let state = viewportState(),
                  !state.filled else { return }
            blankSince = .now
            let startGeometry = scrollGeometry
            blankWatch?.cancel()
            blankWatch = Task { @MainActor [weak self] in
                var noted = false
                for _ in 0..<240 {
                    try? await Task.sleep(for: .milliseconds(16))
                    guard let self, !Task.isCancelled, let since = blankSince else { return }
                    let elapsed = ContinuousClock.now - since
                    if viewportState()?.filled ?? true {
                        blankSince = nil
                        if noted {
                            onDiagnostic?("output: text drawn again after \(Self.milliseconds(elapsed)) ms")
                        }
                        return
                    }
                    if !noted, elapsed >= Self.blankNoteDelay {
                        noted = true
                        onDiagnostic?(
                            "output: visible area blank (\(state.detail)); at the start: \(startGeometry)"
                        )
                    }
                }
                guard let self else { return }
                blankSince = nil
                onDiagnostic?("output: visible area still blank after 4 s; \(scrollGeometry)")
            }
        }

        /// The middle of the visible area: laid out, and inside the range
        /// TextKit's viewport has drawn. Nil when there's nothing to judge
        /// (empty, or the text is shorter than the view).
        private func viewportState() -> (filled: Bool, detail: String)? {
            guard textStorage.length > 0, let layoutManager = textLayoutManager else { return nil }
            let insets = adjustedContentInset
            let visibleHeight = bounds.height - insets.top - insets.bottom
            guard contentSize.height > visibleHeight, visibleHeight > 0 else { return nil }
            let middle = contentOffset.y + insets.top - textContainerInset.top + visibleHeight / 2
            guard let fragment = layoutManager.textLayoutFragment(for: CGPoint(x: 1, y: max(0, middle)))
            else {
                return (false, "no line at the middle of the view")
            }
            let laidOut = fragment.state == .layoutAvailable
            let drawn = layoutManager.textViewportLayoutController.viewportRange.map {
                $0.contains(fragment.rangeInElement.location)
            } ?? false
            return (laidOut && drawn, "laid out \(laidOut), in drawn range \(drawn)")
        }

        private static func milliseconds(_ duration: Duration) -> Int {
            Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000)
        }
    }
#endif
