import MudCore
import SwiftUI

/// Detail editor for one ``Trigger``. Binds live through
/// ``ScriptsModel/binding(forTrigger:)`` so edits persist and apply to the
/// running session immediately.
struct TriggerEditorView: View {
    @Binding var trigger: Trigger

    var body: some View {
        Form {
            Section("Match") {
                Picker("Type", selection: patternKind) {
                    ForEach(PatternKind.allCases) { Text($0.label).tag($0) }
                }
                NamedField("Pattern") {
                    TextField("Pattern", text: patternText.typedAsIs)
                        .gameTextInput()
                        .font(.body.monospaced())
                }
                Toggle("Case sensitive", isOn: $trigger.caseSensitive)
                if trigger.pattern.isInvalid(caseSensitive: trigger.caseSensitive) {
                    Label(
                        "This pattern won't compile — check the regex.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }

            Section("Action") {
                Picker("Send to", selection: $trigger.sendTo) {
                    ForEach(TriggerTarget.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                CommandBodyEditor(title: trigger.sendTo.fieldLabel, text: $trigger.sendText.orEmpty())
                CommandBodyEditor(title: "Script (Lua)", text: $trigger.script.orEmpty())
            }

            Section("Highlight") {
                Toggle("Highlight on match", isOn: highlightEnabled)
                if trigger.highlight != nil {
                    ColorPicker(
                        "Colour", selection: highlightColor, supportsOpacity: false
                    )
                    Toggle("Bold", isOn: highlightBold)
                    Picker("Apply to", selection: highlightScope) {
                        Text("Whole line").tag(TriggerHighlight.Scope.wholeLine)
                        Text("Matched text").tag(TriggerHighlight.Scope.matchedText)
                    }
                }
            }

            TriggerSoundSection(sound: $trigger.sound)

            Section("Test") {
                PatternTestView(pattern: trigger.pattern, caseSensitive: trigger.caseSensitive)
            }

            Section {
                Toggle("Enabled", isOn: $trigger.enabled)
                Toggle("Gag (hide the matched line)", isOn: $trigger.gag)
                Toggle("Keep evaluating later triggers", isOn: $trigger.continueEvaluation)
                Toggle("One-shot (remove after firing)", isOn: $trigger.oneShot)
                NamedField("Sequence") {
                    TextField("Sequence", value: $trigger.sequence, format: .number.grouping(.never))
                }
                NamedField("Group") {
                    TextField("Group", text: $trigger.group.orEmpty())
                        .gameTextInput()
                }
            } header: {
                Text("Options")
            } footer: {
                Text(ScriptEditorText.sequenceAndGroup("triggers"))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(title)
    }

    private var title: String {
        let text = trigger.pattern.text
        return text.isEmpty ? "New Trigger" : text
    }

    private var patternKind: Binding<PatternKind> {
        Binding(
            get: { trigger.pattern.kind },
            set: { trigger.pattern = .make(kind: $0, text: trigger.pattern.text) }
        )
    }

    private var patternText: Binding<String> {
        Binding(
            get: { trigger.pattern.text },
            set: { trigger.pattern = .make(kind: trigger.pattern.kind, text: $0) }
        )
    }

    // MARK: - Highlight bindings (D-105)

    /// A bright yellow whole-line restyle — the classic "make this line jump
    /// out" starting point; tweak from there.
    private static let defaultHighlight = TriggerHighlight(
        foreground: .rgb(red: 255, green: 255, blue: 85)
    )

    private var highlightEnabled: Binding<Bool> {
        Binding(
            get: { trigger.highlight != nil },
            set: { trigger.highlight = $0 ? Self.defaultHighlight : nil }
        )
    }

    private var highlightBold: Binding<Bool> {
        Binding(
            get: { trigger.highlight?.bold ?? false },
            set: { trigger.highlight?.bold = $0 }
        )
    }

    private var highlightScope: Binding<TriggerHighlight.Scope> {
        Binding(
            get: { trigger.highlight?.scope ?? .wholeLine },
            set: { trigger.highlight?.scope = $0 }
        )
    }

    private var highlightColor: Binding<Color> {
        Binding(
            get: {
                guard case .rgb(let red, let green, let blue) = trigger.highlight?.foreground
                else { return Color(red: 1, green: 1, blue: 85 / 255) }
                return Color(
                    red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255
                )
            },
            set: { trigger.highlight?.foreground = Self.ansiColor(from: $0) }
        )
    }

    /// Reduce a picked SwiftUI `Color` to the 24-bit sRGB ``ANSIColor`` the
    /// styling pipeline stores.
    private static func ansiColor(from color: Color) -> ANSIColor {
        #if os(macOS)
            let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .yellow
            return .rgb(
                red: UInt8(clamping: Int(resolved.redComponent * 255)),
                green: UInt8(clamping: Int(resolved.greenComponent * 255)),
                blue: UInt8(clamping: Int(resolved.blueComponent * 255))
            )
        #else
            var red: CGFloat = 1, green: CGFloat = 1, blue: CGFloat = 0, alpha: CGFloat = 1
            UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return .rgb(
                red: UInt8(clamping: Int(red * 255)),
                green: UInt8(clamping: Int(green * 255)),
                blue: UInt8(clamping: Int(blue * 255))
            )
        #endif
    }
}
