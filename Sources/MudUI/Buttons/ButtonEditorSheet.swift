#if os(iOS)
    import MudCore
    import SwiftUI
    import UIKit

    /// Editing a tray button on the device (D-136 (1), I4 #98): its label and
    /// command, its flip (the second command sent by dragging off it), a
    /// toggle's off command, delete, and arranging the page. Tints, icons and
    /// new pages stay with the Mac's editor.
    struct ButtonEditorSheet: View {
        let scripts: ScriptsModel
        let target: ButtonEditTarget

        @Environment(\.dismiss) private var dismiss
        @State private var draft = CommandButton(label: "", action: .command(""))
        @State private var flipLabel = ""
        @State private var flipCommand = ""
        @State private var offCommand = ""
        @State private var loaded = false

        var body: some View {
            NavigationStack {
                Form {
                    Section("Button") {
                        TextField("Label", text: $draft.label)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("button-label")
                        PlainCommandField(commandTitle, text: commandBinding)
                            .accessibilityIdentifier("button-command")
                    }
                    if draft.isToggle {
                        Section("When switched off") {
                            PlainCommandField("Off command", text: $offCommand)
                        }
                    }
                    Section {
                        TextField("Label", text: $flipLabel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        PlainCommandField("Command", text: $flipCommand)
                            .accessibilityIdentifier("button-flip-command")
                    } header: {
                        Text("Drag off to send")
                    } footer: {
                        Text("Press the button and slide off it before letting go to send this instead.")
                    }
                    if case .button(_, let group) = target {
                        Section {
                            NavigationLink("Arrange This Page") {
                                PageArrangeView(scripts: scripts, groupID: group)
                            }
                            Button("Delete Button", role: .destructive) {
                                Task {
                                    await scripts.deleteButton(draft.id)
                                    dismiss()
                                }
                            }
                        }
                    }
                }
                .navigationTitle(isNew ? "New Button" : "Edit Button")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            Task {
                                await save()
                                dismiss()
                            }
                        }
                        .disabled(draft.label.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .onAppear(perform: load)
            }
        }

        private var isNew: Bool {
            if case .new = target { return true }
            return false
        }

        /// A script button's body is Lua; everything else is a command line.
        private var commandTitle: String {
            if case .script = draft.action { return "Script" }
            return "Command"
        }

        /// The action's text, keeping its kind (command, raw send, script,
        /// put-in-line) as the Mac set it.
        private var commandBinding: Binding<String> {
            Binding(
                get: { TrayButtonCell.describeEditable(draft.action) },
                set: { draft.action = draft.action.replacingText($0) }
            )
        }

        private func load() {
            guard !loaded else { return }
            loaded = true
            guard case .button(let id, _) = target,
                  let (_, button) = scripts.buttonBar.find(id) else { return }
            draft = button
            flipLabel = button.flip?.label ?? ""
            flipCommand = button.flip.map { TrayButtonCell.describeEditable($0.action) } ?? ""
            if case .toggle(let off) = button.kind { offCommand = TrayButtonCell.describeEditable(off) }
        }

        private func save() async {
            var button = draft
            let flip = flipCommand.trimmingCharacters(in: .whitespaces)
            button.flip = flip.isEmpty ? nil : CommandButton.Flip(
                label: flipLabel.isEmpty ? flip : flipLabel,
                action: button.flip?.action.replacingText(flip) ?? .command(flip)
            )
            if case .toggle(let off) = button.kind {
                button.kind = .toggle(off: off.replacingText(offCommand))
            }
            switch target {
            case .button(let id, _):
                await scripts.updateButtonBar { bar in
                    for group in bar.groups.indices {
                        if let index = bar.groups[group].buttons.firstIndex(where: { $0.id == id }) {
                            bar.groups[group].buttons[index] = button
                            return
                        }
                    }
                }
            case .new(let groupID):
                await scripts.updateButtonBar { bar in
                    guard let index = bar.groups.firstIndex(where: { $0.id == groupID }) else { return }
                    bar.groups[index].buttons.append(button)
                }
            }
        }
    }

    /// The page's buttons as a list to drag into order.
    private struct PageArrangeView: View {
        let scripts: ScriptsModel
        let groupID: UUID

        var body: some View {
            List {
                ForEach(buttons) { button in
                    Text(button.label).font(.system(.body, design: .monospaced))
                }
                .onMove { offsets, destination in
                    Task { await scripts.moveButtons(inGroup: groupID, from: offsets, to: destination) }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Arrange")
        }

        private var buttons: [CommandButton] {
            scripts.buttonBar.groups.first { $0.id == groupID }?.buttons ?? []
        }
    }

    extension TrayButtonCell {
        /// The editable text of an action (a script's Lua included).
        static func describeEditable(_ action: MacroAction) -> String {
            switch action {
            case .command(let text), .send(let text), .replaceInput(let text), .script(let text): text
            }
        }
    }

    extension MacroAction {
        /// The same kind of action with new text.
        func replacingText(_ text: String) -> MacroAction {
            switch self {
            case .command: .command(text)
            case .send: .send(text)
            case .script: .script(text)
            case .replaceInput: .replaceInput(text)
            }
        }
    }

    /// A text field for a command: nothing that would alter what's typed
    /// (smart quotes would turn `cast 'armor'` into `cast ‘armor’`, and only
    /// UIKit can turn them off), in the editor's form.
    struct PlainCommandField: UIViewRepresentable {
        let placeholder: String
        @Binding var text: String

        init(_ placeholder: String, text: Binding<String>) {
            self.placeholder = placeholder
            _text = text
        }

        func makeUIView(context: Context) -> UITextField {
            let field = UITextField()
            field.placeholder = placeholder
            field.font = .monospacedSystemFont(ofSize: UIFont.labelFontSize, weight: .regular)
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.smartQuotesType = .no
            field.smartDashesType = .no
            field.smartInsertDeleteType = .no
            field.inlinePredictionType = .no
            field.writingToolsBehavior = .none
            field.accessibilityLabel = placeholder
            field.addTarget(
                context.coordinator,
                action: #selector(Coordinator.changed(_:)),
                for: .editingChanged
            )
            return field
        }

        /// Take the width offered, not the text's.
        func sizeThatFits(
            _ proposal: ProposedViewSize,
            uiView field: UITextField,
            context _: Context
        ) -> CGSize? {
            CGSize(
                width: proposal.width ?? field.intrinsicContentSize.width,
                height: field.intrinsicContentSize.height
            )
        }

        func updateUIView(_ field: UITextField, context _: Context) {
            if field.text != text { field.text = text }
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(text: $text)
        }

        final class Coordinator: NSObject {
            let text: Binding<String>

            init(text: Binding<String>) {
                self.text = text
            }

            @objc func changed(_ field: UITextField) {
                text.wrappedValue = field.text ?? ""
            }
        }
    }
#endif
