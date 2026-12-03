import Foundation

/// Targets (S0b item 6, #84; `docs/plans/S0B_ITEM6_PROPOSAL.md`): the quest
/// from `comm.quest`, and S&D's campaign or GQ list from its publish.
extension ActionableStateTracker {
    /// One `comm.quest` packet. A packet that leaves the quest as it was
    /// (a repeated `status`) changes nothing.
    mutating func ingestQuest(json: String, at date: Date) -> Change {
        guard let packet = QuestPacket(json: json),
              let quest = packet.applied(to: state.targets.quest, at: date),
              !quest.sameQuest(as: state.targets.quest)
        else { return .none }
        state.targets.quest = quest
        return Change(state: true, entities: [.targets])
    }

    /// S&D's published model: the list it holds now. A publish that repeats
    /// the list (S&D redraws on every `xcp`) only moves ``TargetList/publishedAt``.
    mutating func ingestTargetList(json: String, at date: Date) -> Change {
        guard let model = SearchAndDestroyModel.decode(json) else { return .none }
        let list = TargetList(model, at: date)
        let changed = !list.sameList(as: state.targets.list)
        state.targets.list = list
        return changed ? Change(state: true, entities: [.targets]) : .none
    }
}

/// One `comm.quest` packet, as the reference package reads it
/// (`aard_vi_review_buffers.xml`). Numbers arrive as JSON numbers in every
/// recording; the reference compares `wait` with `"0"`, so strings are read
/// too.
struct QuestPacket: Equatable {
    let action: String
    var targ: String?
    var room: String?
    var area: String?
    /// `status`'s `target: killed` (in the reference; no recording has it).
    var target: String?
    var status: String?
    /// Minutes left on the quest (`start`, `status`, `reset`'s new wait).
    var timer: Int?
    /// Minutes left on the quest (`killed`, `warning`).
    var time: Int?
    /// Minutes until the next quest (`status`, `comp`, `fail`, `timeout`).
    var wait: Int?

    init?(json: String) {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let action = object["action"] as? String
        else { return nil }
        self.action = action
        targ = object["targ"] as? String
        room = object["room"] as? String
        area = object["area"] as? String
        target = object["target"] as? String
        status = object["status"] as? String
        timer = Self.minutes(object["timer"])
        time = Self.minutes(object["time"])
        wait = Self.minutes(object["wait"])
    }

    private static func minutes(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    /// The quest after this packet, or `nil` when it says nothing the model
    /// keeps (an unknown action or shape).
    func applied(to old: QuestState?, at date: Date) -> QuestState? {
        switch action {
        case "start":
            QuestState(phase: .hunting, target: named, endsAt: after(timer, date), updatedAt: date)
        case "status":
            statusApplied(to: old, at: date)
        case "killed":
            onQuest(.killed, target: old?.target, minutes: time, old: old, at: date)
        case "warning":
            onQuest(
                old.flatMap { $0.isOnQuest ? $0.phase : nil } ?? .hunting,
                target: old?.target,
                minutes: time,
                old: old,
                at: date
            )
        case "reset":
            off(wait: timer, at: date)
        case "comp", "fail", "timeout":
            off(wait: wait, at: date)
        case "ready":
            off(wait: 0, at: date)
        default:
            nil
        }
    }

    /// `status`: the game's answer about the quest now.
    private func statusApplied(to old: QuestState?, at date: Date) -> QuestState? {
        if wait != nil { return off(wait: wait, at: date) }
        if status == "ready" { return off(wait: 0, at: date) }
        // `target: killed` (the reference's), or `targ: missing`: the target
        // is the one already known.
        let phase: QuestState.Phase? = target == "killed" ? .killed : targ == "missing" ? .missing : nil
        if let phase { return onQuest(phase, target: old?.target, minutes: timer, old: old, at: date) }
        return named.map { onQuest(.hunting, target: $0, minutes: timer, old: old, at: date) }
    }

    private func after(_ minutes: Int?, _ date: Date) -> Date? {
        minutes.map { date.addingTimeInterval(TimeInterval($0) * 60) }
    }

    /// On a quest; a packet without minutes keeps the known end.
    private func onQuest(
        _ phase: QuestState.Phase,
        target: QuestState.Target?,
        minutes: Int?,
        old: QuestState?,
        at date: Date
    ) -> QuestState {
        QuestState(phase: phase, target: target, endsAt: after(minutes, date) ?? old?.endsAt, updatedAt: date)
    }

    /// Off a quest: waiting `wait` minutes, or ready when there is none.
    private func off(wait: Int?, at date: Date) -> QuestState {
        guard let wait, wait > 0 else { return QuestState(phase: .ready, updatedAt: date) }
        return QuestState(phase: .waiting, availableAt: after(wait, date), updatedAt: date)
    }

    /// The target `start` or `status` names.
    private var named: QuestState.Target? {
        guard let targ, !targ.isEmpty else { return nil }
        return QuestState.Target(mob: targ, room: room ?? "", area: area ?? "")
    }
}

extension QuestState {
    /// Whether `other` is the same quest, whenever each packet came.
    func sameQuest(as other: QuestState?) -> Bool {
        guard let other else { return false }
        return phase == other.phase && target == other.target && endsAt == other.endsAt
            && availableAt == other.availableAt
    }
}
