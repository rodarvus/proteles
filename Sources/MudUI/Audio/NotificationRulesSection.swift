import MudCore
import SwiftUI

/// The notification-rule editor (#14), in the Mac's Preferences ▸
/// Notifications and iOS's Settings (I9). Phase-2 keyword / channel rules plus
/// phase-3 regex keywords, low-HP and quest-ready triggers, per-rule sound,
/// and optional title/body templates. The host stores the rules.
public struct NotificationRulesSection: View {
    @Binding private var rules: [NotificationRule]
    @State private var draftKind: DraftKind = .keyword
    @State private var draftText = ""
    @State private var draftPercent = 25

    private enum DraftKind: String, CaseIterable, Identifiable {
        case keyword, regex, channel, hpBelow, questReady
        var id: String {
            rawValue
        }

        var title: String {
            switch self {
            case .keyword: "Keyword"
            case .regex: "Regex"
            case .channel: "Channel"
            case .hpBelow: "HP below"
            case .questReady: "Quest ready"
            }
        }

        var needsText: Bool {
            self == .keyword || self == .regex || self == .channel
        }
    }

    public init(rules: Binding<[NotificationRule]>) {
        _rules = rules
    }

    private func setRules(_ rules: [NotificationRule]) {
        self.rules = rules
    }

    /// A binding over one field of the rule with `id`, writing the whole set back.
    private func field<Value>(
        _ rule: NotificationRule,
        _ keyPath: WritableKeyPath<NotificationRule, Value>
    ) -> Binding<Value> {
        Binding(
            get: { (rules.first { $0.id == rule.id } ?? rule)[keyPath: keyPath] },
            set: { newValue in
                var all = rules
                guard let index = all.firstIndex(where: { $0.id == rule.id }) else { return }
                all[index][keyPath: keyPath] = newValue
                setRules(all)
            }
        )
    }

    public var body: some View {
        Section("Custom rules") {
            if rules.isEmpty {
                Text("Add a keyword/regex (any output line), a channel, a low-HP alert, or quest-ready.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(rules) { ruleRow($0) }
            addRow
        }
    }

    /// The threshold of an `.hpBelow` rule, editable in place (you shouldn't
    /// have to delete + re-add the rule to tune the percent).
    private func thresholdBinding(_ rule: NotificationRule) -> Binding<Int> {
        Binding(
            get: {
                let current = rules.first { $0.id == rule.id } ?? rule
                if case .hpBelow(let percent) = current.trigger { return percent }
                return 25
            },
            set: { newValue in
                var all = rules
                guard let index = all.firstIndex(where: { $0.id == rule.id }) else { return }
                all[index].trigger = .hpBelow(newValue)
                setRules(all)
            }
        )
    }

    private func ruleRow(_ rule: NotificationRule) -> some View {
        DisclosureGroup {
            Picker("Sound", selection: field(rule, \.sound)) {
                ForEach(Self.sounds(for: rule), id: \.self) { Text($0.displayName).tag($0) }
            }
            if case .keyword = rule.trigger {
                Toggle("Match as regular expression", isOn: field(rule, \.regex))
            }
            if case .hpBelow(let percent) = rule.trigger {
                Stepper(
                    "Threshold: \(percent)%",
                    value: thresholdBinding(rule),
                    in: 1...99,
                    step: 5
                )
            }
            TextField("Title (optional)", text: field(rule, \.titleTemplate))
            TextField(
                "Body (optional, tokens: {line} {player} {channel} {percent})",
                text: field(rule, \.bodyTemplate)
            )
            #if os(iOS)
                // Not in the row, where a finger aiming for the arrow that
                // opens the rule could delete it.
                Button("Delete Rule", role: .destructive) { delete(rule) }
            #endif
        } label: {
            HStack {
                Toggle(rule.displayLabel, isOn: field(rule, \.enabled)).labelsHidden()
                Text(rule.displayLabel).lineLimit(1)
                Spacer()
                #if os(macOS)
                    Button(role: .destructive) { delete(rule) } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete \(rule.displayLabel)")
                #endif
            }
        }
    }

    private func delete(_ rule: NotificationRule) {
        setRules(rules.filter { $0.id != rule.id })
    }

    /// The sounds a rule can choose. The named ones are macOS's own: iOS
    /// doesn't have them, so it offers Default and Silent, and keeps showing a
    /// Mac choice a rule arrived with (which plays as Default there).
    static func sounds(for rule: NotificationRule) -> [NotificationRule.Sound] {
        #if os(iOS)
            let choices: [NotificationRule.Sound] = [.default, .silent]
            return choices.contains(rule.sound) ? choices : choices + [rule.sound]
        #else
            NotificationRule.Sound.allCases
        #endif
    }

    private var addRow: some View {
        HStack {
            Picker("Kind of rule", selection: $draftKind) {
                ForEach(DraftKind.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
            if draftKind.needsText {
                TextField(draftKind == .channel ? "channel name" : "text to match", text: $draftText)
                    .onSubmit(addDraft)
                    .autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
            } else if draftKind == .hpBelow {
                // A compact value label + bare stepper arrows — a string-label
                // Stepper is wide and pushed "Add" off the right edge.
                Text("\(draftPercent)%").monospacedDigit().frame(width: 40, alignment: .leading)
                Stepper("HP below", value: $draftPercent, in: 1...99, step: 5)
                    .labelsHidden().fixedSize()
            }
            Spacer()
            Button("Add", action: addDraft).disabled(!canAdd)
        }
    }

    private var canAdd: Bool {
        draftKind.needsText ? !draftText.trimmingCharacters(in: .whitespaces).isEmpty : true
    }

    private func addDraft() {
        guard canAdd else { return }
        let text = draftText.trimmingCharacters(in: .whitespaces)
        let rule = switch draftKind {
        case .keyword: NotificationRule(trigger: .keyword(text))
        case .regex: NotificationRule(trigger: .keyword(text), regex: true)
        case .channel: NotificationRule(trigger: .channel(text))
        case .hpBelow: NotificationRule(trigger: .hpBelow(draftPercent))
        case .questReady: NotificationRule(trigger: .questReady)
        }
        setRules(rules + [rule])
        draftText = ""
    }
}
