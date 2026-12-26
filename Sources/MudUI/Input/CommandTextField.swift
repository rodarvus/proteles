#if os(iOS)
    import GameController
    import MudCore
    import SwiftUI
    import UIKit

    /// The iOS command field's `UITextField` (I4, #98). Everything that would
    /// alter a command stays off, as in I1: capitalisation, autocorrect, spell
    /// checking, smart punctuation, inline predictions, Writing Tools. Return
    /// sends and keeps the keyboard up; an empty Return sends a bare Enter.
    ///
    /// On top of that: a grey ghost hint after the text, the accessory row on
    /// the software keyboard, masked entry while the game has echo off, and on
    /// a hardware keyboard ↑/↓ history, Tab/Shift-Tab completion, → for the
    /// ghost, Esc to end a cycle, and the user's macro, keypad and
    /// button-hotkey layers.
    final class CommandTextField: UITextField, UITextFieldDelegate {
        weak var controller: CommandLineController?
        private(set) var accessoryBar: CommandAccessoryBar?
        private let ghostLabel = UILabel()
        /// Presses a key layer took, so their key-up never reaches the field.
        private var swallowed = Set<ObjectIdentifier>()

        /// The completion suffix shown after the text, or `nil`.
        var ghostSuffix: String? {
            didSet {
                ghostLabel.text = ghostSuffix
                setNeedsLayout()
            }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            configure()
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        private func configure() {
            placeholder = CommandLineController.Prompt.command.rawValue
            font = UIFontMetrics(forTextStyle: .body).scaledFont(
                for: .monospacedSystemFont(ofSize: 17, weight: .regular)
            )
            adjustsFontForContentSizeCategory = true
            autocapitalizationType = .none
            autocorrectionType = .no
            spellCheckingType = .no
            smartQuotesType = .no
            smartDashesType = .no
            smartInsertDeleteType = .no
            inlinePredictionType = .no
            writingToolsBehavior = .none
            returnKeyType = .send
            enablesReturnKeyAutomatically = false // an empty Return is a command too
            accessibilityIdentifier = "command-field"
            accessibilityLabel = "Command"
            delegate = self
            setContentHuggingPriority(.defaultLow, for: .horizontal)
            addTarget(self, action: #selector(edited), for: .editingChanged)

            ghostLabel.textColor = .tertiaryLabel
            ghostLabel.isAccessibilityElement = false
            ghostLabel.isHidden = true
            addSubview(ghostLabel)

            let bar = CommandAccessoryBar()
            bar.field = self
            accessoryBar = bar
            updateAccessory()
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(keyboardsChanged),
                name: .GCKeyboardDidConnect,
                object: nil
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(keyboardsChanged),
                name: .GCKeyboardDidDisconnect,
                object: nil
            )
        }

        /// The natural size never grows past the empty field's: a text field's
        /// natural width is its text's, so a long recalled line would
        /// otherwise widen the whole screen. The bar gives the field its width.
        override var intrinsicContentSize: CGSize {
            let size = super.intrinsicContentSize
            if (text ?? "").isEmpty {
                restingWidth = size.width
                return size
            }
            return CGSize(width: min(size.width, restingWidth ?? size.width), height: size.height)
        }

        /// The natural width with no text (the placeholder's).
        private var restingWidth: CGFloat?

        // MARK: - Masked entry

        /// Mask what's typed while the game has echo off. The text is cleared
        /// on the switch, so a half-typed command never shows as dots or a
        /// password as text.
        func setMasked(_ masked: Bool) {
            guard isSecureTextEntry != masked else { return }
            text = ""
            ghostSuffix = nil
            isSecureTextEntry = masked
            accessibilityLabel = masked ? "Password" : "Command"
            if isFirstResponder { reloadInputViews() }
        }

        // MARK: - The row on the keyboard / the shortcuts bar

        /// On iPad the field's shortcuts go where iPadOS puts every app's: the
        /// system shortcuts bar (above the on-screen keyboard, and floating at
        /// the bottom with a hardware keyboard). Its full-size keyboard already
        /// has the symbols. On iPhone, which has no shortcuts bar, the field's
        /// own row rides on the keyboard, and only on the on-screen one: with a
        /// hardware keyboard its keys already do the row's job.
        /// The shortcuts bar's groups as the system set them up.
        private var systemShortcuts: (leading: [UIBarButtonItemGroup], trailing: [UIBarButtonItemGroup])?

        private var usesShortcutsBar: Bool {
            UIDevice.current.userInterfaceIdiom == .pad
        }

        private func updateAccessory() {
            if usesShortcutsBar {
                inputAccessoryView = nil
                configureShortcutsBar(candidates: [])
            } else {
                inputAccessoryView = GCKeyboard.coalesced == nil ? accessoryBar : nil
            }
        }

        /// Show completion candidates (full words, best first) as chips on the
        /// row or the shortcuts bar.
        func show(candidates: [String]) {
            if usesShortcutsBar {
                configureShortcutsBar(candidates: candidates)
            } else {
                accessoryBar?.show(candidates: candidates)
            }
        }

        /// The candidates only, beside the system's own buttons. History is on
        /// the arrow keys and the input bar's ↑ button; the shortcuts bar is
        /// for suggestions (I4 iPad sitting, 2026-12-14; #114 makes them good).
        /// The bar is left exactly as the system set it up until there's a
        /// suggestion: iPadOS decides whether to show it when the field takes
        /// focus, and one customised to empty stays hidden.
        private func configureShortcutsBar(candidates: [String]) {
            let item = inputAssistantItem
            if systemShortcuts == nil {
                guard !candidates.isEmpty else { return }
                systemShortcuts = (item.leadingBarButtonGroups, item.trailingBarButtonGroups)
            }
            let system = systemShortcuts ?? ([], [])
            let chips = candidates.map { word in
                barItem(title: word, label: word) { $0.accept(candidate: word) }
            }
            item.trailingBarButtonGroups = (chips.isEmpty
                ? []
                : [UIBarButtonItemGroup(barButtonItems: chips, representativeItem: nil)]) + system.trailing
        }

        private func barItem(
            title: String,
            label: String,
            action: @escaping (CommandLineController) -> Void
        ) -> UIBarButtonItem {
            let item = UIBarButtonItem(title: title, primaryAction: UIAction { [weak self] _ in
                guard let controller = self?.controller else { return }
                action(controller)
            })
            item.accessibilityLabel = label
            return item
        }

        @objc private func keyboardsChanged() {
            updateAccessory()
            if isFirstResponder { reloadInputViews() }
        }

        // MARK: - Ghost hint

        override func layoutSubviews() {
            super.layoutSubviews()
            layoutGhost()
        }

        private func layoutGhost() {
            ghostLabel.font = font
            guard let ghost = ghostSuffix, !ghost.isEmpty, !isSecureTextEntry,
                  let end = position(from: endOfDocument, offset: 0)
            else {
                ghostLabel.isHidden = true
                return
            }
            let caret = caretRect(for: end)
            let size = ghostLabel.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: bounds.height))
            let editing = editingRect(forBounds: bounds)
            // Only while the text and its hint fit: a scrolled field would
            // put the hint in the wrong place.
            let fits = caret.maxX + size.width <= editing.maxX
            ghostLabel.isHidden = !fits
            ghostLabel.frame = CGRect(
                x: caret.maxX,
                y: editing.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
        }

        // MARK: - Editing

        @objc private func edited() {
            controller?.textEdited()
        }

        func textFieldShouldReturn(_: UITextField) -> Bool {
            controller?.submit()
            return false // keep the keyboard up
        }

        /// Select a 1-based column range (`endColumn` < 0: to the end), the
        /// script API's convention.
        func select(startColumn: Int, endColumn: Int) {
            let length = (text ?? "").utf16.count
            let start = min(max(0, startColumn - 1), length)
            let end = endColumn < 0 ? length : min(max(0, endColumn), length)
            guard let from = position(from: beginningOfDocument, offset: min(start, end)),
                  let to = position(from: beginningOfDocument, offset: max(start, end))
            else { return }
            selectedTextRange = textRange(from: from, to: to)
        }

        // MARK: - Hardware keyboard

        override var keyCommands: [UIKeyCommand]? {
            let commands = [
                command(UIKeyCommand.inputUpArrow, [], #selector(previousLine), "Previous Command"),
                command(UIKeyCommand.inputDownArrow, [], #selector(nextLine), "Next Command"),
                command("\t", [], #selector(completeForward), "Complete Word"),
                command("\t", .shift, #selector(completeBackward), "Previous Completion"),
                command(UIKeyCommand.inputRightArrow, [], #selector(takeGhost), nil),
                command(UIKeyCommand.inputEscape, [], #selector(cancelCompletion), nil)
            ]
            return commands + (super.keyCommands ?? [])
        }

        private func command(
            _ input: String,
            _ modifiers: UIKeyModifierFlags,
            _ action: Selector,
            _ title: String?
        ) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
            command.wantsPriorityOverSystemBehavior = true
            if let title { command.discoverabilityTitle = title }
            return command
        }

        @objc private func previousLine() {
            controller?.recallPrevious()
        }

        @objc private func nextLine() {
            controller?.recallNext()
        }

        @objc private func completeForward() {
            controller?.complete(forward: true)
        }

        @objc private func completeBackward() {
            controller?.complete(forward: false)
        }

        /// → takes the ghost hint; without one it moves the caret as usual.
        @objc private func takeGhost() {
            if controller?.acceptGhost() == true { return }
            guard let range = selectedTextRange,
                  let next = position(from: range.end, offset: range.isEmpty ? 1 : 0)
            else { return }
            selectedTextRange = textRange(from: next, to: next)
        }

        @objc private func cancelCompletion() {
            _ = controller?.endCompletion()
        }

        /// Offer each key press to the user's macro, keypad and button-hotkey
        /// layers first (D-102's precedence, via `MacroKeyDispatch`); a key
        /// they take never types.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            var unhandled = Set<UIPress>()
            for press in presses {
                if let key = press.key, handleMacroKey(key) {
                    swallowed.insert(ObjectIdentifier(press))
                    continue
                }
                unhandled.insert(press)
            }
            if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let rest = presses.filter { swallowed.remove(ObjectIdentifier($0)) == nil }
            if !rest.isEmpty { super.pressesEnded(rest, with: event) }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let rest = presses.filter { swallowed.remove(ObjectIdentifier($0)) == nil }
            if !rest.isEmpty { super.pressesCancelled(rest, with: event) }
        }

        private func handleMacroKey(_ key: UIKey) -> Bool {
            guard let controller, let onMacroKey = controller.onMacroKey, !isSecureTextEntry,
                  let chord = HIDKeyMap.keyChord(
                      hidUsage: key.keyCode.rawValue,
                      modifiers: Self.modifiers(key.modifierFlags)
                  )
            else { return false }
            switch onMacroKey(chord, controller.isEmpty) {
            case .notHandled:
                return false
            case .handled:
                return true
            case .replaceInput(let text):
                controller.recall(text)
                return true
            }
        }

        static func modifiers(_ flags: UIKeyModifierFlags) -> KeyModifiers {
            var modifiers: KeyModifiers = []
            if flags.contains(.command) { modifiers.insert(.command) }
            if flags.contains(.alternate) { modifiers.insert(.option) }
            if flags.contains(.control) { modifiers.insert(.control) }
            if flags.contains(.shift) { modifiers.insert(.shift) }
            return modifiers
        }
    }

    /// The field as a SwiftUI view, bound to its controller.
    struct CommandTextFieldRepresentable: UIViewRepresentable {
        let controller: CommandLineController

        func makeUIView(context _: Context) -> CommandTextField {
            let field = CommandTextField()
            field.controller = controller
            controller.field = field
            field.placeholder = controller.prompt.rawValue
            field.setMasked(controller.echoOff)
            Task { @MainActor in field.becomeFirstResponder() }
            return field
        }

        func updateUIView(_ field: CommandTextField, context _: Context) {
            if field.controller !== controller {
                field.controller = controller
                controller.field = field
                field.placeholder = controller.prompt.rawValue
                field.setMasked(controller.echoOff)
            }
        }
    }
#endif
