#if os(iOS)
    import MudCore
    import SwiftUI

    /// A button's drag-off flip (D-136), edited in the Buttons tab now that
    /// the tray no longer edits in place (D-143).
    struct ButtonFlipSection: View {
        @Binding var button: CommandButton

        var body: some View {
            Section {
                Toggle("Drag off to send something else", isOn: hasFlip)
                if let flip = button.flip {
                    NamedField("Label while off") {
                        TextField("Label while off", text: Binding(
                            get: { flip.label },
                            set: { button.flip?.label = $0 }
                        ))
                    }
                    CommandBodyEditor(title: "Command", text: Binding(
                        get: { button.flip?.action.text ?? "" },
                        set: { button.flip?.action = .command($0) }
                    ))
                }
            } header: {
                Text("Drag off")
            } footer: {
                Text("Press the button, then slide off it before letting go, to send this instead.")
            }
        }

        private var hasFlip: Binding<Bool> {
            Binding(
                get: { button.flip != nil },
                set: { button.flip = $0 ? CommandButton.Flip(label: button.label, action: .command("")) : nil
                }
            )
        }
    }

    /// A button's optional key (D-143): it fires the button from a hardware
    /// keyboard, as a macro's key does on the Mac. Keys come over with the
    /// Mac's macros; recording one on iOS waits until it's asked for (Apple's
    /// iPad keyboards have no F-keys or keypad).
    struct ButtonKeySection: View {
        @Binding var button: CommandButton

        var body: some View {
            Section {
                if let key = button.hotkeyEcho {
                    // A quiet Clear in the row: the button's own delete is
                    // the red row at the foot of the editor.
                    LabeledContent("Key") {
                        HStack(spacing: 12) {
                            Text(KeyChordFormatter.describe(key))
                            Button("Clear") { button.hotkeyEcho = nil }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Clear the key")
                        }
                    }
                } else {
                    LabeledContent("Key", value: "None")
                }
            } header: {
                Text("Key")
            } footer: {
                Text("A key fires the button from a hardware keyboard. Keys come from your Mac's macros.")
            }
        }
    }
#endif
