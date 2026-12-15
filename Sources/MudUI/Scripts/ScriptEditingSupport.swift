import MudCore
import SwiftUI

/// The selectable kinds of ``TriggerPattern`` (shared by the trigger and
/// alias editors, which both match on a ``TriggerPattern``).
enum PatternKind: String, CaseIterable, Identifiable {
    case substring, beginsWith, exact, wildcard, regex

    var id: String {
        rawValue
    }

    var label: String {
        switch self {
        case .substring: "Contains"
        case .beginsWith: "Begins with"
        case .exact: "Exact line"
        case .wildcard: "Wildcard (* ?)"
        case .regex: "Regex"
        }
    }
}

extension TriggerPattern {
    /// Which ``PatternKind`` this pattern is.
    var kind: PatternKind {
        switch self {
        case .substring: .substring
        case .beginsWith: .beginsWith
        case .exact: .exact
        case .wildcard: .wildcard
        case .regex: .regex
        }
    }

    /// The pattern's literal/source text (the associated value).
    var text: String {
        switch self {
        case .substring(let value), .beginsWith(let value), .exact(let value),
             .wildcard(let value), .regex(let value):
            value
        }
    }

    /// Rebuild a pattern from a kind and text — used by the editors' two
    /// independent controls (a kind picker and a text field).
    static func make(kind: PatternKind, text: String) -> TriggerPattern {
        switch kind {
        case .substring: .substring(text)
        case .beginsWith: .beginsWith(text)
        case .exact: .exact(text)
        case .wildcard: .wildcard(text)
        case .regex: .regex(text)
        }
    }
}

extension AliasTarget {
    var label: String {
        switch self {
        case .world: "Send to MUD"
        case .execute: "Re-process as input"
        case .script: "Run as Lua script"
        case .output: "Echo locally"
        }
    }
}

extension TriggerTarget {
    var label: String {
        switch self {
        case .world: "Send to MUD"
        case .execute: "Re-process as input"
        case .output: "Echo locally"
        }
    }

    /// The send field's placeholder, matched to where the text will go.
    var fieldLabel: String {
        switch self {
        case .world: "Send to MUD"
        case .execute: "Command (runs through aliases)"
        case .output: "Text to echo"
        }
    }
}

/// A multi-line command/script body field. A `TextEditor`, because Return
/// must insert a line — a multiline `TextField` *submits* on Return, which
/// made multi-line button bodies impossible to type (live feedback,
/// 2026-06-10). Each line of a command body is sent separately on fire.
struct CommandBodyEditor: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .frame(minHeight: 44, maxHeight: 150)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
        }
        .padding(.vertical, 2)
    }
}

/// A field with its name always shown beside it, on both platforms. The
/// Mac's grouped forms already showed a field's title as a label; iOS
/// showed it only as placeholder text, gone once the field had a value,
/// which left numbers and names unexplained in the editors.
struct NamedField<Field: View>: View {
    let name: String
    let field: Field

    init(_ name: String, @ViewBuilder field: () -> Field) {
        self.name = name
        self.field = field()
    }

    var body: some View {
        LabeledContent(name) {
            field
                .labelsHidden()
            #if os(iOS)
                .multilineTextAlignment(.trailing)
            #endif
        }
    }
}

extension Binding where Value == String? {
    /// Bridge an optional-string model field to a `TextField`: an empty
    /// field reads/writes as `nil`.
    func orEmpty() -> Binding<String> {
        Binding<String>(
            get: { wrappedValue ?? "" },
            set: { wrappedValue = $0.isEmpty ? nil : $0 }
        )
    }
}

/// Footer wording the script editors share.
enum ScriptEditorText {
    /// What Sequence and Group mean, for triggers or aliases.
    static func sequenceAndGroup(_ kind: String) -> String {
        "Sequence sets the order: lower numbers are checked first. "
            + "Group: a name to switch several \(kind) on or off together."
    }
}
