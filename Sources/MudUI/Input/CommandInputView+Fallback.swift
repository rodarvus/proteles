import MudCore
import SwiftUI

#if os(iOS)
    import UIKit

    /// The iOS command field, first milestone (I1): a single-line `UITextField`
    /// that sends on Return and keeps the keyboard up. UIKit rather than a
    /// SwiftUI `TextField` because only UIKit can turn off smart punctuation,
    /// which turns `cast 'armor'` into `cast ‘armor’`.
    ///
    /// Everything that would alter a command is off: capitalisation,
    /// autocorrect, spell checking, smart quotes, dashes and spacing, inline
    /// predictions and Writing Tools. An empty Return sends a bare Enter, which
    /// the game uses at prompts. History, completion and the key row arrive in
    /// I4; the parameters below them are accepted for API parity and unused.
    struct CommandField: View {
        let onSubmit: (String) -> Void
        let onSubmitBatch: ([String]) -> Void
        let onMacroKey: (@MainActor (KeyChord, Bool) -> MacroKeyOutcome)?
        var vocabulary: (@MainActor () -> CompletionVocabulary)?
        var spellChecking = false
        var ghostHint = true
        var autoRepeatLastCommand = false
        var commandInputEdits: AsyncStream<CommandInputEdit>?
        var onHeightChange: (CGFloat) -> Void = { _ in }

        /// The row height, following Dynamic Type.
        @ScaledMetric(relativeTo: .body) private var height: CGFloat = 32

        var body: some View {
            CommandTextField(onSubmit: onSubmit)
                .onChange(of: height, initial: true) { _, newHeight in
                    onHeightChange(newHeight)
                }
        }
    }

    /// The `UITextField` behind ``CommandField``.
    private struct CommandTextField: UIViewRepresentable {
        let onSubmit: (String) -> Void

        func makeUIView(context: Context) -> UITextField {
            let field = UITextField()
            field.placeholder = "Send command..."
            field.font = UIFontMetrics(forTextStyle: .body).scaledFont(
                for: .monospacedSystemFont(ofSize: 17, weight: .regular)
            )
            field.adjustsFontForContentSizeCategory = true
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.smartQuotesType = .no
            field.smartDashesType = .no
            field.smartInsertDeleteType = .no
            field.inlinePredictionType = .no
            field.writingToolsBehavior = .none
            field.returnKeyType = .send
            // An empty Return is a command too (a bare Enter).
            field.enablesReturnKeyAutomatically = false
            field.accessibilityIdentifier = "command-field"
            field.accessibilityLabel = "Command"
            field.delegate = context.coordinator
            field.setContentHuggingPriority(.defaultLow, for: .horizontal)
            Task { @MainActor in field.becomeFirstResponder() }
            return field
        }

        func updateUIView(_: UITextField, context: Context) {
            context.coordinator.onSubmit = onSubmit
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(onSubmit: onSubmit)
        }

        final class Coordinator: NSObject, UITextFieldDelegate {
            var onSubmit: (String) -> Void

            init(onSubmit: @escaping (String) -> Void) {
                self.onSubmit = onSubmit
            }

            /// Send, clear, and keep the keyboard: returning `false` stops
            /// the field from ending editing.
            func textFieldShouldReturn(_ textField: UITextField) -> Bool {
                onSubmit(textField.text ?? "")
                textField.text = ""
                return false
            }
        }
    }
#endif
