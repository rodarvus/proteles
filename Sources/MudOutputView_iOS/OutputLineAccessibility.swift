#if os(iOS)
    import Foundation
    import MudOutputCore
    import UIKit

    /// The per-line accessibility tree's text half (D-120, #105): which
    /// rendered lines become elements, with what label and storage range.
    ///
    /// Derived from ``RenderedDocument/renderedLineSpans``, so it follows the
    /// rendered document exactly: appends add elements, eviction trims remove
    /// them, and the count stays bounded by the document's own bound. Blank
    /// lines are skipped: an element that reads as nothing is noise to a
    /// screen-reader user swiping line by line.
    enum OutputLineAccessibility {
        struct Entry: Equatable {
            /// The line's text, without its separator.
            let label: String
            /// The line's characters in the text storage, separator excluded.
            let range: NSRange
        }

        static func entries(spans: [RenderedLineSpan], text: NSString) -> [Entry] {
            var entries: [Entry] = []
            entries.reserveCapacity(spans.count)
            var start = 0
            for span in spans {
                defer { start += span.utf16Length }
                guard start + span.utf16Length <= text.length else { break }
                var length = span.utf16Length
                if length > 0, text.character(at: start + length - 1) == 0x0A {
                    length -= 1
                }
                let range = NSRange(location: start, length: length)
                let label = text.substring(with: range)
                guard !label.allSatisfy(\.isWhitespace) else { continue }
                entries.append(Entry(label: label, range: range))
            }
            return entries
        }
    }

    /// One output line as an accessibility element. Its frame is computed
    /// when the screen reader asks for it, from the text view's current
    /// layout, so building the tree lays nothing out.
    final class OutputLineElement: UIAccessibilityElement {
        let range: NSRange

        init(container: MudOutputTextView, label: String, range: NSRange) {
            self.range = range
            super.init(accessibilityContainer: container)
            accessibilityLabel = label
            accessibilityTraits = .staticText
        }

        override var accessibilityFrame: CGRect {
            get {
                guard let textView = accessibilityContainer as? MudOutputTextView else { return .zero }
                let rect = textView.layoutRect(for: range)
                guard !rect.isNull else { return .zero }
                return UIAccessibility.convertToScreenCoordinates(rect, in: textView)
            }
            set { super.accessibilityFrame = newValue }
        }
    }
#endif
