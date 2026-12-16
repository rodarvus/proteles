import Foundation

/// What the iOS S&D peek shows (D-144, #124): the hunt it leads with, the
/// living targets after it, and its title. Pure, so the rules are tested
/// apart from the view.
public extension SearchAndDestroyModel {
    /// The hunt the peek leads with.
    enum Focus: Equatable, Sendable {
        /// The quest mob. `targeted` when S&D is hunting it, so `nx` and `go`
        /// walk its rooms.
        case quest(Quest, targeted: Bool)
        /// A campaign or global-quest target. `targeted` when it is S&D's
        /// current target.
        case target(Target, targeted: Bool)

        public var isTargeted: Bool {
            switch self {
            case .quest(_, let targeted), .target(_, let targeted): targeted
            }
        }
    }

    /// The quest mob is alive (`qstat` 2).
    var questIsAlive: Bool {
        quest?.status == "2"
    }

    /// The quest mob is dead and the questor waits (`qstat` 3).
    var questIsKilled: Bool {
        quest?.status == "3"
    }

    /// The hunt to lead with: the quest while S&D hunts it (a quest taken
    /// during a campaign is the active hunt, as on the Mac), else S&D's
    /// current target, else a live quest, else the first living target.
    /// The last two aren't targeted yet: the peek offers to hunt them.
    var focus: Focus? {
        if let quest, questIsAlive, questIsTarget {
            return .quest(quest, targeted: true)
        }
        if let current = targets.first(where: \.current) {
            return .target(current, targeted: true)
        }
        if let quest, questIsAlive {
            return .quest(quest, targeted: false)
        }
        if let first = targets.first(where: { !$0.dead }) {
            return .target(first, targeted: false)
        }
        return nil
    }

    /// Up to `limit` living targets after the focus, in list order, then
    /// wrapping to the living ones before it. The focus itself is never
    /// among them.
    func upcoming(limit: Int) -> [Target] {
        let focusIndex: Int? = if case .target(let target, _) = focus { target.index } else { nil }
        let living = targets.filter { !$0.dead && $0.index != focusIndex }
        guard let focusIndex else { return Array(living.prefix(limit)) }
        let after = living.filter { $0.index > focusIndex }
        let before = living.filter { $0.index < focusIndex }
        return Array((after + before).prefix(limit))
    }

    /// Mobs still to kill: a global quest's rows count their quantity.
    var livingCount: Int {
        targets.filter { !$0.dead }.reduce(0) { $0 + max(1, $1.qty ?? 1) }
    }

    /// The campaign or global quest with its targets left, and of how many
    /// when S&D knows the whole list ("Campaign · 3 of 13"); `nil` on
    /// neither.
    var activityTitle: String? {
        let name = switch activity {
        case "cp": "Campaign"
        case "gq": "Global quest"
        default: String?.none
        }
        guard let name else { return nil }
        guard !targets.isEmpty else { return name }
        let left = livingCount
        if let totalTargets, totalTargets >= left {
            return "\(name) · \(left) of \(totalTargets)"
        }
        return "\(name) · \(left)"
    }

    /// The peek's title: "Quest" while the quest leads, so a quest taken
    /// during a campaign is never mistaken for a campaign target; else the
    /// campaign or global quest.
    var huntTitle: String {
        if case .quest = focus { return "Quest" }
        if let activityTitle { return activityTitle }
        return questIsAlive || questIsKilled ? "Quest" : "Search & Destroy"
    }

    /// A new campaign can be taken: Aardwolf allows one and none is on.
    var campaignIsReady: Bool {
        canRequestCampaign && !playerOnCP && activity != "cp"
    }

    /// What can be taken now, for the S&D icon's badge: "C" a campaign, "Q"
    /// a quest, "C Q" both; `nil` neither.
    var readyLetters: String? {
        let letters = [campaignIsReady ? "C" : nil, canRequestQuest ? "Q" : nil].compactMap(\.self)
        return letters.isEmpty ? nil : letters.joined(separator: " ")
    }
}
