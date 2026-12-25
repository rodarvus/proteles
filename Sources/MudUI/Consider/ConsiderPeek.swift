#if os(iOS)
    import MudCore
    import SwiftUI

    /// Consider as an iOS peek (D-146): the room's mobs, numbered, coloured by
    /// how they con, in rows a finger can hit. A tap attacks, as a click does
    /// on the Mac; a long press says which keyword is used and offers a look
    /// or a consider first. The card's controls are ``ConsiderPeekControls``.
    public struct ConsiderPeek: View {
        private let model: ConsiderPanelModel

        public init(model: ConsiderPanelModel) {
            self.model = model
        }

        public var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                if let message = model.snapshot.message {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                }
                ForEach(Array(model.snapshot.mobs.enumerated()), id: \.element.id) { offset, mob in
                    if offset > 0 { Divider() }
                    row(mob, position: offset + 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .buttonStyle(.plain)
        }

        private func row(_ mob: ConsiderMob, position: Int) -> some View {
            let gone = mob.dead || mob.left
            return Button { if !gone { model.attack(position) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(position)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 18, alignment: .trailing)
                    ForEach(ConsiderColour.auraFlags(mob.rawFlags)) { flag in
                        Text(flag.id).font(.footnote).foregroundStyle(flag.color)
                    }
                    Text(mob.name)
                        .font(.callout.weight(mob.attacked ? .bold : .regular))
                        .foregroundStyle(ConsiderColour.color(for: mob.colour))
                        .strikethrough(mob.dead)
                        .italic(mob.left)
                    Spacer(minLength: 8)
                    if !mob.detail.isEmpty {
                        Text(mob.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .opacity(gone ? 0.5 : 1)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .contextMenu {
                if !gone {
                    let target = "\(mob.index).'\(mob.keyword)'"
                    Section("\(mob.index).\(mob.keyword)\(ConsiderColour.source(mob))") {
                        if mob.unattackable == nil {
                            Button("Attack", systemImage: "flame") { model.attack(position) }
                        }
                        Button("Look", systemImage: "eye") { model.send("look \(target)") }
                        Button("Consider", systemImage: "scalemass") { model.send("consider \(target)") }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint(gone || mob.unattackable != nil ? "" : "Attacks it")
        }
    }

    /// The Consider card's controls, in its title bar: refresh, the automatic
    /// refresh, and the sweep, kept in a menu so a stray tap can't start one.
    public struct ConsiderPeekControls: View {
        private let model: ConsiderPanelModel

        public init(model: ConsiderPanelModel) {
            self.model = model
        }

        public var body: some View {
            let auto = model.snapshot.auto != .off
            HStack(spacing: 0) {
                Button { model.refresh() } label: { icon("arrow.clockwise") }
                    .accessibilityLabel("Refresh")
                Button { model.toggleEnabled() } label: { icon(auto ? "bolt.fill" : "bolt.slash") }
                    .accessibilityLabel("Auto-refresh while closed")
                    .accessibilityValue(auto ? "On" : "Off")
                Menu {
                    Section("Attacks with “\(model.snapshot.defaultCommand)”") {
                        Button("Attack all", systemImage: "flame", role: .destructive) { model.attackAll() }
                    }
                } label: {
                    icon("ellipsis")
                }
                .accessibilityLabel("More Consider actions")
            }
        }

        private func icon(_ name: String) -> some View {
            Image(systemName: name)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
    }
#endif
