#if os(iOS)
    import MudCore
    import MudOutputCore
    import UIKit

    /// Selection, copy with colour, and links (I3, #97). The view is its own
    /// `UITextViewDelegate`.
    extension MudOutputTextView {
        /// The three macOS "copy with colour" formats, through the same
        /// MudOutputCore encoders.
        enum CopyFormat: CaseIterable {
            case colourCodes, aardwolfCodes, html

            var title: String {
                switch self {
                case .colourCodes: "Copy with Colour Codes"
                case .aardwolfCodes: "Copy as Aardwolf Codes"
                case .html: "Copy as HTML"
                }
            }

            func encode(_ text: NSAttributedString) -> String {
                switch self {
                case .colourCodes: SGREncoder().encode(text)
                case .aardwolfCodes: AardwolfCodeEncoder().encode(text)
                case .html: HTMLEncoder().encode(text)
                }
            }
        }

        /// `range` of the output encoded as `format`; nil for an empty or
        /// out-of-bounds range.
        func copyText(in range: NSRange, as format: CopyFormat) -> String? {
            guard range.length > 0, NSMaxRange(range) <= textStorage.length else { return nil }
            return format.encode(textStorage.attributedSubstring(from: range))
        }

        /// The command a `proteles-cmd:` link sends; nil for any other link
        /// (web links keep the system's action and open in Safari).
        static func command(for url: URL) -> String? {
            let string = url.absoluteString
            guard CommandLinkURI.isCommandURI(string) else { return nil }
            return CommandLinkURI.decode(string)
        }

        // MARK: - UITextViewDelegate

        /// The edit menu: the system's items (plain Copy among them) plus the
        /// three colour formats.
        public func textView(
            _: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard range.length > 0 else { return nil }
            let copies = CopyFormat.allCases.map { format in
                UIAction(title: format.title) { [weak self] _ in
                    guard let text = self?.copyText(in: range, as: format) else { return }
                    UIPasteboard.general.string = text
                }
            }
            return UIMenu(children: suggestedActions + [
                UIMenu(options: .displayInline, children: copies)
            ])
        }

        /// A tap on a `proteles-cmd:` link sends its command; any other link
        /// keeps the system's action.
        public func textView(
            _: UITextView,
            primaryActionFor textItem: UITextItem,
            defaultAction: UIAction
        ) -> UIAction? {
            guard case .link(let url) = textItem.content, let command = Self.command(for: url) else {
                return defaultAction
            }
            return UIAction(title: command) { [weak self] _ in self?.onCommand?(command) }
        }
    }
#endif
