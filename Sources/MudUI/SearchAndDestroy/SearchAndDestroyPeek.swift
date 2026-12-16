#if os(iOS)
    import MudCore
    import SwiftUI

    /// Search and Destroy as an iOS peek (D-144, #124). Small, it leads with
    /// the hunt (the quest while S&D hunts it, else the campaign or global
    /// quest target), the room buttons, and the next living targets; large,
    /// it lists every target with the buttons kept below. The card fits its
    /// content both ways, so the two sizes are this view's, not the card's.
    public struct SearchAndDestroyPeek: View {
        private let model: SnDPanelModel
        private let expanded: Bool
        private let measuring: Bool
        private let onToggleExpanded: () -> Void

        /// Living targets listed under the hunt on the small card.
        static let upcomingCount = 2

        /// - Parameters:
        ///   - expanded: the large card, with every target.
        ///   - measuring: laid out at its natural size, with no scroll view,
        ///     to measure the card (D-139).
        public init(
            model: SnDPanelModel,
            expanded: Bool,
            measuring: Bool = false,
            onToggleExpanded: @escaping () -> Void
        ) {
            self.model = model
            self.expanded = expanded
            self.measuring = measuring
            self.onToggleExpanded = onToggleExpanded
        }

        public var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                if let quest = model.joinableGlobalQuest { joinLine(quest) }
                content
            }
            .buttonStyle(.plain)
            .modifier(Measured(measuring: measuring))
        }

        @ViewBuilder private var content: some View {
            if !model.isInstalled {
                message("Search & Destroy isn't installed. Install it on your Mac, "
                    + "then bring your setup across with Import from Mac.")
            } else if let snd = model.model, snd.focus != nil || snd.questIsKilled {
                hunt(snd)
            } else {
                idle(model.model)
            }
        }

        /// A global quest the game says you can join (D-144): the card's
        /// first line, `gq join <n>`.
        private func joinLine(_ quest: JoinableGlobalQuest) -> some View {
            let phase = quest.phase == .preparing ? "starting" : "running"
            // A quest number, not a quantity: no "8,849".
            let number = String(quest.number)
            return VStack(spacing: 0) {
                Button { model.run(quest.joinCommand) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "globe").accessibilityHidden(true)
                        Text("Join global quest \(number)").font(.body.weight(.semibold))
                        Text("· \(phase)").font(.subheadline).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .foregroundStyle(SnDPalette.complete)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(SnDPalette.complete.opacity(0.16))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Join global quest \(number), \(phase)")
                .accessibilityHint("Sends gq join \(number)")
                Divider()
            }
        }

        // MARK: - The hunt

        private func hunt(_ snd: SearchAndDestroyModel) -> some View {
            let focus = snd.focus
            let questLeads = if case .quest = focus { true } else { false }
            return VStack(alignment: .leading, spacing: 0) {
                questLine(snd)
                // The large card's list carries a hunted target, highlighted;
                // only a quest leads above it.
                if let focus, !expanded || questLeads || snd.targets.isEmpty {
                    focusBlock(focus, highlighted: expanded && questLeads)
                    if focus.isTargeted, !expanded { roomButtons }
                }
                if questLeads, !snd.targets.isEmpty, let heading = snd.activityTitle {
                    if !(focus?.isTargeted ?? false) || expanded { Divider() }
                    Text(heading)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
                }
                if expanded, !snd.targets.isEmpty {
                    targetList(snd)
                    if focus?.isTargeted == true {
                        Divider()
                        roomButtons
                    }
                } else if focus != nil {
                    upcoming(snd)
                }
            }
        }

        /// The quest, when it isn't what the card leads with: a live one to
        /// switch to (tap: `xqt`, S&D's retarget), or a killed one to hand in.
        @ViewBuilder
        private func questLine(_ snd: SearchAndDestroyModel) -> some View {
            if let quest = snd.quest, snd.questIsKilled {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(quest.mob ?? "Quest mob") killed").font(.body.weight(.semibold))
                        Text("Return to the questor").font(.subheadline)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(SnDPalette.complete)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(SnDPalette.complete.opacity(0.16))
                .accessibilityElement(children: .combine)
                Divider()
            } else if let quest = snd.quest, snd.questIsAlive, case .target = snd.focus {
                Button { model.run("xqt") } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "flag.fill").accessibilityHidden(true)
                        Text("Quest: \(quest.mob ?? "quest mob")").lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(SnDPalette.accent)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(SnDPalette.accent.opacity(0.14))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Quest: \(quest.mob ?? "quest mob")")
                .accessibilityHint("Hunts the quest mob")
                Divider()
            }
        }

        /// What the card leads with. A quest carries the flag the Mac uses.
        /// Until S&D hunts it, the block is a button that starts the hunt,
        /// as tapping a target row does (`xcp <n>`, or `xqt` for the quest).
        @ViewBuilder
        private func focusBlock(_ focus: SearchAndDestroyModel.Focus, highlighted: Bool) -> some View {
            let block = VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    switch focus {
                    case .quest(let quest, _):
                        Image(systemName: "flag.fill")
                            .foregroundStyle(SnDPalette.accent)
                            .accessibilityLabel("Quest:")
                        Text(quest.mob ?? "Quest mob")
                    case .target(let target, _):
                        Text("\(target.index)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(Self.name(of: target))
                        if target.express { Self.expressTag }
                    }
                }
                .font(.headline)
                Text(Self.location(of: focus)).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 14).padding(.top, 10)
            .padding(.bottom, focus.isTargeted && !highlighted && !expanded ? 0 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? SnDPalette.accent.opacity(0.2) : .clear)
            .contentShape(Rectangle())
            if focus.isTargeted {
                block.accessibilityElement(children: .combine)
            } else {
                Button {
                    switch focus {
                    case .quest: model.run("xqt")
                    case .target(let target, _): model.selectTarget(target.index)
                    }
                } label: { block }
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Hunts it")
            }
        }

        // MARK: - Buttons

        /// The room buttons, while S&D hunts the lead: S&D's `nx-` and `nx`
        /// walk its room list back and on, `go` runs to the first room.
        private var roomButtons: some View {
            HStack(spacing: 8) {
                action("Previous", systemImage: "chevron.left", command: "nx-", label: "Previous room")
                action("Next room", command: "nx", prominent: true)
                action("Go", command: "go", label: "Go to the first room")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }

        private func action(
            _ title: String,
            systemImage: String? = nil,
            command: String,
            prominent: Bool = false,
            label: String? = nil
        ) -> some View {
            Button { model.run(command) } label: {
                HStack(spacing: 4) {
                    if let systemImage { Image(systemName: systemImage) }
                    Text(title).lineLimit(1)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(prominent ? Color.black : Color.primary)
                .padding(.horizontal, 14)
                .frame(maxWidth: prominent ? .infinity : nil, minHeight: 44)
                .background(
                    prominent ? SnDPalette.accent : Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .fixedSize(horizontal: !prominent, vertical: false)
            .accessibilityLabel(label ?? title)
        }

        // MARK: - Targets

        /// The small card's next living targets, and the way to see them all.
        @ViewBuilder
        private func upcoming(_ snd: SearchAndDestroyModel) -> some View {
            let next = snd.upcoming(limit: Self.upcomingCount)
            ForEach(next) { target in
                Divider()
                targetRow(target, focused: false, twoLines: false)
            }
            let shown = next.count + (snd.focus.map { if case .target = $0 { 1 } else { 0 } } ?? 0)
            if snd.targets.count > shown {
                Divider()
                Button(action: onToggleExpanded) {
                    HStack(spacing: 6) {
                        Text("Show all \(snd.targets.count) targets")
                        Image(systemName: "chevron.down").accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SnDPalette.accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
        }

        /// Every target, the hunted one marked, dead ones struck through.
        @ViewBuilder
        private func targetList(_ snd: SearchAndDestroyModel) -> some View {
            let focused: Int? = if case .target(let target, true) = snd.focus { target.index } else { nil }
            let rows = VStack(spacing: 0) {
                ForEach(snd.targets) { target in
                    targetRow(target, focused: target.index == focused, twoLines: true)
                    Divider()
                }
            }
            if measuring {
                rows
            } else {
                ScrollView { rows }
            }
        }

        /// A target; tapping it hunts it (`xcp <n>`, as on the Mac).
        private func targetRow(
            _ target: SearchAndDestroyModel.Target,
            focused: Bool,
            twoLines: Bool
        ) -> some View {
            Button { model.selectTarget(target.index) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(target.index)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 22, alignment: .trailing)
                    let name = HStack(spacing: 6) {
                        Text(Self.name(of: target))
                            .font(.callout.weight(focused ? .semibold : .regular))
                            .strikethrough(target.dead)
                            .foregroundStyle(target.dead ? .secondary : .primary)
                        if target.express, !target.dead { Self.expressTag }
                    }
                    let place = Text(Self.location(of: target)).font(.footnote).foregroundStyle(.secondary)
                    if twoLines {
                        VStack(alignment: .leading, spacing: 1) { name; place }
                    } else {
                        name
                        place
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, twoLines ? 6 : 0)
                .frame(minHeight: 44)
                .background(focused ? SnDPalette.accent.opacity(0.2) : .clear)
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint(target.dead ? "Dead" : "Hunts this target")
        }

        // MARK: - Nothing to hunt

        /// Nothing to hunt: whether a campaign and a quest can be taken.
        private func idle(_ snd: SearchAndDestroyModel?) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if snd?.activity == "cp" || snd?.activity == "gq" {
                        // On one, before S&D has read its targets.
                        chip("No targets listed yet", color: .secondary)
                    } else if snd?.campaignIsReady == true {
                        chip("Campaign ready", color: SnDPalette.complete)
                    } else {
                        chip("Campaign not ready", color: .secondary)
                    }
                    questChip(snd)
                }
                Button { model.scan() } label: {
                    Text("Re-check campaign and quest")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SnDPalette.accent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 14).padding(.top, 10)
            .frame(minWidth: 280, alignment: .leading)
        }

        /// "Quest ready", or the wait until it is; nothing when S&D doesn't
        /// know yet.
        @ViewBuilder
        private func questChip(_ snd: SearchAndDestroyModel?) -> some View {
            if snd?.canRequestQuest == true {
                chip("Quest ready", color: SnDPalette.complete)
            } else if let next = snd?.nextQuestTime, snd?.quest?.status == "1" {
                // A 30 s tick, not relative-style text, as on the Mac
                // (relative text kept SwiftUI's formatter busy, #61).
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let minutes = max(0, Int(((next - context.date.timeIntervalSince1970) / 60).rounded(.up)))
                    chip(minutes > 0 ? "Quest in \(minutes)m" : "Quest soon", color: .secondary)
                }
            }
        }

        private func chip(_ text: String, color: Color) -> some View {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.white.opacity(0.1), in: Capsule())
                .lineLimit(1)
        }

        private func message(_ text: String) -> some View {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 260, alignment: .leading)
                .padding(14)
        }

        // MARK: - Text

        /// The name, with a global quest's count ("3× a goblin").
        static func name(of target: SearchAndDestroyModel.Target) -> String {
            let mob = target.mob ?? "Target \(target.index)"
            if let qty = target.qty, qty > 1 { return "\(qty)× \(mob)" }
            return mob
        }

        /// Where it is, in S&D's own terms: the room and area keyword for a
        /// room target, the area keyword for an area target.
        static func location(of target: SearchAndDestroyModel.Target) -> String {
            let place = switch target.linkType {
            case "room": [target.room, target.area].compactMap(\.self).joined(separator: " · ")
            case "unknown": target.location ?? "Location unknown"
            default: target.area ?? target.location ?? "Location unknown"
            }
            return target.unlikely ? place + " · unlikely" : place
        }

        static func location(of focus: SearchAndDestroyModel.Focus) -> String {
            switch focus {
            case .quest(let quest, _): location(of: quest)
            case .target(let target, _): location(of: target)
            }
        }

        /// S&D's "express": a mob it knows is always in the same room, so
        /// `xcp` goes straight there.
        static var expressTag: some View {
            Text("express")
                .font(.caption.weight(.semibold))
                .foregroundStyle(SnDPalette.express)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .overlay(Capsule().strokeBorder(SnDPalette.express.opacity(0.6), lineWidth: 1))
                .accessibilityLabel("express")
        }

        static func location(of quest: SearchAndDestroyModel.Quest) -> String {
            let place = [quest.room, quest.areaName ?? quest.area].compactMap(\.self).joined(separator: " · ")
            return place.isEmpty ? "Quest" : place
        }
    }

    /// S&D's extra actions, in the peek card's title bar (D-144).
    public struct SearchAndDestroyMenu: View {
        private let model: SnDPanelModel

        public init(model: SnDPanelModel) {
            self.model = model
        }

        public var body: some View {
            Menu {
                Button("Quick scan") { model.run("qs") }
                Button("Hunt trick") { model.run("ht") }
                Button("Refresh the list") { model.run("xgui ref") }
                Button("Re-check campaign and quest") { model.scan() }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More Search & Destroy actions")
        }
    }

    /// At its natural size while measured (D-139).
    private struct Measured: ViewModifier {
        let measuring: Bool

        func body(content: Content) -> some View {
            if measuring {
                content.fixedSize()
            } else {
                content
            }
        }
    }
#endif
