#if os(iOS)
    import MudCore
    import SwiftUI

    /// The room's custom exits, in a row under the movement pad and as wide
    /// as it (#115, D-147). Its slot is always there, empty in most rooms, so
    /// the pad never moves. Two exits show side by side when both fit; else
    /// the first shows, with a menu of the rest. A long press on an exit says
    /// what it sends and where it leads.
    struct CustomExitRowView: View {
        let row: MovementPad.CustomExitRow
        /// The room the row is about.
        let room: Int?
        /// Takes an exit, by its command.
        let onTake: (String) -> Void
        /// Asks the game what the exits it only shows as `other` are called.
        let onAsk: () async -> [NamedCustomExit]
        /// Takes such an exit and adds it to the map.
        let onMap: (NamedCustomExit) -> Void
        /// The game didn't name any: the player types the command.
        let onMapByHand: () -> Void

        static let height: CGFloat = 44
        private static let spacing: CGFloat = 4

        @State private var taken = 0
        @State private var isAsking = false
        /// Numbers the questions; entering a room voids the one before.
        @State private var question = 0
        /// What the game answered, while the choice is on screen.
        @State private var named: [NamedCustomExit] = []
        @State private var isChoosing = false

        var body: some View {
            content
                .buttonStyle(.plain)
                .frame(width: MovementPadView.size.width, height: Self.height)
                .sensoryFeedback(.impact(weight: .light), trigger: taken)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Custom exits")
                .accessibilityIdentifier("custom-exits")
                // An answer is about the room it was asked in.
                .onChange(of: room) {
                    question += 1
                    isAsking = false
                    isChoosing = false
                }
        }

        @ViewBuilder private var content: some View {
            switch row {
            case .empty:
                Color.clear.accessibilityHidden(true)
            case .unmapped:
                Button(action: ask) {
                    label(isAsking ? "…" : "other ?").foregroundStyle(.white.opacity(0.7))
                }
                .background(Color.white.opacity(0.12), in: shape)
                .disabled(isAsking)
                .accessibilityLabel("Unmapped custom exit")
                .accessibilityHint("Asks the game its name, to add it to the map")
                .confirmationDialog(
                    "Not on your map",
                    isPresented: $isChoosing,
                    titleVisibility: .visible
                ) {
                    ForEach(named) { exit in
                        Button("\(exit.command) → \(exit.destination)") { onMap(exit) }
                    }
                } message: {
                    Text("Takes the exit and adds it to your map. Stay in the new room until it's confirmed.")
                }
            case .exits(let exits):
                if exits.count == 1 {
                    key(exits[0])
                } else if exits.count == 2 {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Self.spacing) {
                            key(exits[0], truncates: false)
                            key(exits[1], truncates: false)
                        }
                        firstAndMenu(exits)
                    }
                } else {
                    firstAndMenu(exits)
                }
            }
        }

        private func ask() {
            isAsking = true
            question += 1
            let asked = question
            Task {
                let exits = await onAsk()
                guard asked == question else { return }
                isAsking = false
                if exits.isEmpty {
                    onMapByHand()
                } else {
                    named = exits
                    isChoosing = true
                }
            }
        }

        private func firstAndMenu(_ exits: [MovementPad.CustomExitKey]) -> some View {
            HStack(spacing: Self.spacing) {
                key(exits[0])
                Menu {
                    ForEach(exits.dropFirst()) { exit in
                        Button { take(exit) } label: {
                            Text(exit.label)
                            if let detail = detail(exit) { Text(detail) }
                        }
                    }
                } label: {
                    Text("+\(exits.count - 1)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: Self.height)
                        .background(fill, in: shape)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("\(exits.count - 1) more custom exits")
            }
        }

        private func key(_ exit: MovementPad.CustomExitKey, truncates: Bool = true) -> some View {
            Button { take(exit) } label: {
                label(exit.label, truncates: truncates).foregroundStyle(.white)
            }
            .background(fill, in: shape)
            .contentShape(.contextMenuPreview, shape)
            .contextMenu {
                Section(exit.destination.map { "To \($0)" } ?? "") {
                    Button(exit.command) { take(exit) }
                }
            }
            .accessibilityLabel(exit.label)
            .accessibilityHint(exit.destination.map { "Leads to \($0)" } ?? "")
        }

        /// What the menu says under a name: the command it stands for, or
        /// where a command leads.
        private func detail(_ exit: MovementPad.CustomExitKey) -> String? {
            exit.label == exit.command ? exit.destination : exit.command
        }

        private func label(_ text: String, truncates: Bool = true) -> some View {
            Text(text)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(truncates ? 0.8 : 1)
                .fixedSize(horizontal: !truncates, vertical: false)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: Self.height)
                .contentShape(Rectangle())
        }

        private func take(_ exit: MovementPad.CustomExitKey) {
            taken += 1
            onTake(exit.command)
        }

        private var shape: RoundedRectangle {
            RoundedRectangle(cornerRadius: 12)
        }

        private var fill: Color {
            Color.accentColor.opacity(ButtonTrayView.fillOpacity)
        }
    }
#endif
