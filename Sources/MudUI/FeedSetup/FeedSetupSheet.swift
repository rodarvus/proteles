import MudCore
import SwiftUI

/// #87's one-time offer for a character: what's off, what each is for, what
/// turning tags on costs, and the three answers (`docs/plans/TAG_SETUP_PROPOSAL.md`).
/// Cross-platform SwiftUI, so the iOS app reuses it. Keyboard-first: Return
/// accepts, Escape is "Not now".
public struct FeedSetupSheet: View {
    let offer: FeedOffer
    let onAnswer: (FeedOfferChoice, Bool) -> Void
    @State private var dontCheckAgain = false

    public init(offer: FeedOffer, onAnswer: @escaping (FeedOfferChoice, Bool) -> Void) {
        self.offer = offer
        self.onAnswer = onAnswer
    }

    /// Turning any tag family on costs the game's paging; `invmon` alone
    /// doesn't.
    private var costsPaging: Bool {
        offer.missing.contains { $0 != .invmon }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Game feeds for \(offer.character)")
                .font(.title2.weight(.semibold))
            if offer.missing.isEmpty {
                Text("Everything Proteles reads from Aardwolf is already on for \(offer.character).")
            } else {
                Text("Proteles reads these Aardwolf settings, and they're off for \(offer.character):")
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(offer.missing, id: \.self) { setting in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(setting.displayName).fontWeight(.medium)
                            Text(setting.purpose).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.leading, 8)
            }
            Text(
                "Proteles can also ask for your worn gear and spellbook at each login, hidden, "
                    + "so they're current from the start."
            )
            if costsPaging {
                Text(
                    "Turning tags on turns off the game's scroll and paging. In Aardwolf's words: "
                        + "\u{201C}If tags are enabled, scroll will be disabled, to prevent any interference "
                        + "from paging prompts.\u{201D} Proteles hides the tag markers in its output."
                )
                .foregroundStyle(.secondary)
            }
            Text("Change this later with `feeds`, `feeds on` or `feeds off`.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Toggle("Don't check this character again", isOn: $dontCheckAgain)
            HStack {
                if !offer.missing.isEmpty {
                    Button("Show the commands") { onAnswer(.showCommands, dontCheckAgain) }
                }
                Spacer()
                Button("Not now", role: .cancel) { onAnswer(.notNow, dontCheckAgain) }
                    .keyboardShortcut(.cancelAction)
                Button(offer.missing.isEmpty ? "Yes, keep them current" : "Turn these on") {
                    onAnswer(.turnOn, dontCheckAgain)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: 520)
    }
}
