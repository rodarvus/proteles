import MudAppCore
import MudCore
import MudUI
import SwiftUI

/// The answers to the game's question, as buttons above the input (#127): a
/// tap sends the word as if typed. A long list scrolls.
struct AnswerRow: View {
    let answers: LoginAnswers
    let onAnswer: (String) -> Void
    @State private var height: CGFloat = 0
    /// Three rows and a bit, so a longer list shows there's more.
    @ScaledMetric(relativeTo: .body) private var maxHeight: CGFloat = 176

    var body: some View {
        ScrollView {
            FlowLayout(spacing: 8) {
                ForEach(answers.answers) { answer in
                    Button(answer.title) { onAnswer(answer.command) }
                        .font(.subheadline.monospaced())
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
                        .buttonStyle(.plain)
                        .accessibilityLabel(answer.spoken ?? answer.title)
                        .accessibilityHint("Sends this answer")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, maxHeight))
        .background(.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("answer-row")
    }
}

/// Left to right, wrapping to the next row when one is full.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width: width)
        return CGSize(
            width: rows.map(\.width).max() ?? 0,
            height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        )
    }

    func placeSubviews(
        in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()
    ) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1].width += spacing + size.width
            } else {
                rows.append(Row(width: size.width))
            }
            rows[rows.count - 1].items.append(index)
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

/// "Save Rowan's login?", once, after a login typed by hand has worked.
struct SaveLoginCard: View {
    let character: String
    let onSave: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Save \(character)’s login?").font(.headline)
                Text("Next time, Proteles logs you in. The password is saved in the keychain.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button(action: onDecline) { Text("Not Now").frame(maxWidth: .infinity, minHeight: 30) }
                    .buttonStyle(.bordered)
                    .tint(.primary)
                    .accessibilityIdentifier("save-login-decline")
                Button(action: onSave) { Text("Save").frame(maxWidth: .infinity, minHeight: 30) }
                    .buttonStyle(.borderedProminent)
                    .tint(.deepBlue)
                    .accessibilityIdentifier("save-login")
            }
        }
        .padding(16)
        .frame(maxWidth: 440)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.background))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("save-login-card")
    }
}

/// Looks after the keyboard and the field while the player answers the
/// game's questions. On an iPhone the keyboard steps aside for a question
/// with buttons, comes back for one that's typed, and goes once they're in
/// the game, so the movement pad shows.
struct ArrivalGuide: ViewModifier {
    let model: ClientModel
    let live: SessionLiveState

    private struct Moment: Equatable {
        let question: String?
        let answers: LoginAnswers?
    }

    private var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    func body(content: Content) -> some View {
        let arrival = model.arrival
        content
            .task(id: Moment(question: live.loginQuestion?.text, answers: arrival.answers)) {
                await settle(question: live.loginQuestion?.text, answers: arrival.answers)
            }
            .onChange(of: live.serverEchoing) { updatePrompt() }
            .onChange(of: arrival.isByHand) { updatePrompt() }
            .onChange(of: arrival.entries) {
                if arrival.isByHand, isPhone, model.commandLine.hasNoText {
                    model.commandLine.dismissKeyboard()
                }
                arrival.arrived()
            }
            .onChange(of: live.connectionState) { _, state in
                if state == .disconnected { arrival.disconnected() }
            }
    }

    private func updatePrompt() {
        model.commandLine.prompt = live.serverEchoing
            ? .password
            : model.arrival.isByHand ? .answer : .command
    }

    private func settle(question: String?, answers: LoginAnswers?) async {
        guard question != nil || answers != nil else { return }
        model.arrival.questionAsked()
        // The question and its answers come one after the other.
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled, isPhone, model.arrival.isByHand, model.commandLine.hasNoText else { return }
        if let answers, !answers.needsKeyboard {
            model.commandLine.dismissKeyboard()
        } else {
            model.commandLine.focus()
        }
    }
}
