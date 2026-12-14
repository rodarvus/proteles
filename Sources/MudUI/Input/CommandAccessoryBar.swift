#if os(iOS)
    import UIKit

    /// The row that rides on the software keyboard (I4, #98; DESIGN_IOS.md
    /// §4): history ↓, up to three completion chips, the stash, the symbols
    /// games use that the iOS keyboard buries, and a key to hide the keyboard.
    /// Its contents are fixed (D-122). With a hardware keyboard attached the
    /// field leaves it off.
    final class CommandAccessoryBar: UIInputView {
        weak var field: CommandTextField?

        /// Symbols commands need that sit a layer or two down on the iOS
        /// keyboard (spell quotes, command stacking, paths, maths).
        static let symbols = ["'", "\"", ";", ":", "/", "\\", "-", "=", "+", "(", ")", "@", "#", "*"]

        private let chipStack = UIStackView()
        private let height: CGFloat = 48

        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 48), inputViewStyle: .keyboard)
            allowsSelfSizing = true
            build()
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override var intrinsicContentSize: CGSize {
            CGSize(width: UIView.noIntrinsicMetric, height: height)
        }

        private func build() {
            let next = iconButton("chevron.down", label: "Next command") { [weak self] in
                self?.field?.controller?.recallNext()
            }
            let hide = iconButton("keyboard.chevron.compact.down", label: "Hide keyboard") { [weak self] in
                self?.field?.controller?.dismissKeyboard()
            }

            chipStack.axis = .horizontal
            chipStack.spacing = 6
            // Hidden while empty: an empty stack has no width of its own and
            // the row would stretch it, pushing the keys out of view.
            chipStack.isHidden = true
            let stash = textButton(
                "stash",
                label: "Stash",
                hint: "Swaps what you're typing with the stashed line"
            ) {
                [weak self] in self?.field?.controller?.swapStash()
            }
            let symbolButtons = Self.symbols.map { symbol in
                textButton(symbol, label: Self.spokenName(symbol), hint: nil) { [weak self] in
                    self?.field?.insertText(symbol)
                }
            }
            let content = UIStackView(arrangedSubviews: [chipStack, stash] + symbolButtons)
            content.axis = .horizontal
            content.spacing = 6
            content.alignment = .center

            let scroll = UIScrollView()
            scroll.showsHorizontalScrollIndicator = false
            scroll.addSubview(content)
            for view in [next, scroll, hide, content] {
                view.translatesAutoresizingMaskIntoConstraints = false
            }
            addSubview(next)
            addSubview(scroll)
            addSubview(hide)

            // The end keys keep their place; the scrolling middle takes the rest.
            let guide = safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                next.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 4),
                next.centerYAnchor.constraint(equalTo: centerYAnchor),
                hide.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -4),
                hide.centerYAnchor.constraint(equalTo: centerYAnchor),
                scroll.leadingAnchor.constraint(equalTo: next.trailingAnchor, constant: 4),
                scroll.trailingAnchor.constraint(equalTo: hide.leadingAnchor, constant: -4),
                scroll.topAnchor.constraint(equalTo: topAnchor),
                scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
                content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
                content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
            ])
        }

        /// Show `candidates` (full words, best first) as chips.
        func show(candidates: [String]) {
            chipStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for word in candidates {
                let chip = textButton(word, label: word, hint: "Completes the word", filled: true) {
                    [weak self] in self?.field?.controller?.accept(candidate: word)
                }
                chipStack.addArrangedSubview(chip)
            }
            chipStack.isHidden = candidates.isEmpty
        }

        // MARK: - Buttons

        private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: symbol)
            let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
            button.accessibilityLabel = label
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            return button
        }

        private func textButton(
            _ title: String,
            label: String,
            hint: String?,
            filled: Bool = false,
            action: @escaping () -> Void
        ) -> UIButton {
            var config = filled ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
            var attributed = AttributedString(title)
            attributed.font = UIFont.monospacedSystemFont(ofSize: 17, weight: .regular)
            config.attributedTitle = attributed
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
            config.titleLineBreakMode = .byClipping
            let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.accessibilityLabel = label
            button.accessibilityHint = hint
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            return button
        }

        /// VoiceOver names for the symbol keys.
        static func spokenName(_ symbol: String) -> String {
            [
                "'": "apostrophe", "\"": "quote", ";": "semicolon", ":": "colon",
                "/": "slash", "\\": "backslash", "-": "minus", "=": "equals", "+": "plus",
                "(": "left parenthesis", ")": "right parenthesis", "@": "at", "#": "hash",
                "*": "asterisk"
            ][symbol] ?? symbol
        }
    }
#endif
