import Foundation
@testable import MudCore

/// Item 6's quest pin and invariants for ``StateRecorder`` (S0b item 6, #84;
/// `docs/plans/S0B_ITEM6_PROPOSAL.md` §8). `comm.quest` packets are read
/// here a second time with `JSONSerialization`, without the model's parser:
///
/// - **Pin:** packets per action, and at each `status` packet, whether the
///   quest the model kept since the last packet agrees with the game's own
///   answer: the target it names, the wait it gives, or "ready".
/// - **Invariants:** a `start` leaves the model hunting its `targ`, a
///   `killed` leaves it killed, and `comp`/`fail`/`timeout` leave no open
///   quest.
///
/// S&D's campaign and GQ lists aren't recorded, so the corpus can't replay
/// them; `SearchAndDestroyTargetsTests` drives the real plugin instead.
extension StateRecorder {
    struct QuestPin: Codable, Equatable {
        /// `comm.quest` packets by action.
        var actions: [String: Int] = [:]
        /// `status target agree`, `status wait first`, …
        var checks: [String: Int] = [:]
    }

    /// How far the model's minute-rounded wait may sit from the game's.
    private static let waitSlack: TimeInterval = 90

    mutating func checkQuest(_ message: GMCPMessage, before: QuestState?, at date: Date, index: Int) {
        guard message.package.lowercased() == "comm.quest",
              let data = message.json.data(using: .utf8),
              let packet = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let action = packet["action"] as? String
        else { return }
        questPin.actions[action, default: 0] += 1
        let after = tracker.state.targets.quest
        switch action {
        case "status": checkStatus(packet, before: before, at: date)
        case "start":
            if after?.phase != .hunting || after?.target?.mob != packet["targ"] as? String {
                questViolations.append("\(index): start left \(String(describing: after?.phase))")
            }
        case "killed":
            if after?.phase != .killed {
                questViolations.append("\(index): killed left \(String(describing: after?.phase))")
            }
        case "comp", "fail", "timeout":
            if after?.isOnQuest != false { questViolations.append("\(index): \(action) left a quest open") }
        default: break
        }
    }

    /// The game's `status` answer against the quest the model kept.
    private mutating func checkStatus(_ packet: [String: Any], before: QuestState?, at date: Date) {
        let kind: String
        let agrees: Bool
        if let wait = Self.minutes(packet["wait"]) {
            kind = "wait"
            let expected = date.addingTimeInterval(TimeInterval(wait) * 60)
            agrees = before?.phase == .waiting
                && abs((before?.availableAt ?? .distantPast).timeIntervalSince(expected)) <= Self.waitSlack
        } else if packet["status"] as? String == "ready" {
            kind = "ready"
            agrees = before?.phase == .ready || (before?.phase == .waiting
                && (before?.availableAt ?? .distantFuture) <= date.addingTimeInterval(Self.waitSlack))
        } else if let targ = packet["targ"] as? String, targ != "missing" {
            kind = "target"
            agrees = before?.isOnQuest == true && before?.target?.mob == targ
        } else {
            return
        }
        let verdict = before == nil ? "first" : agrees ? "agree" : "disagree"
        questPin.checks["status \(kind) \(verdict)", default: 0] += 1
    }

    private static func minutes(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        return (value as? String).flatMap { Int($0) }
    }
}
