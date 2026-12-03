import Foundation

/// What you are sent to kill now (S0b item 6, #84;
/// `docs/plans/S0B_ITEM6_PROPOSAL.md`): D-121's "quest targets", by the
/// activity that sets them. The two halves are independent, as the
/// activities are: you can be on a quest and a campaign at once.
///
/// - ``quest``: the quest's one target, from `comm.quest` GMCP. Known
///   whatever plugins are installed.
/// - ``list``: the campaign or global-quest list Search-and-Destroy built
///   and last published. Campaigns and GQs reach the client only as prose,
///   which S&D parses; without S&D the list stays unknown, never empty. S&D
///   owns it: the model never builds or edits one.
public struct Targets: Sendable, Equatable {
    /// `nil` until `comm.quest` has arrived this connection.
    public internal(set) var quest: QuestState?
    /// `nil` until S&D has published a list.
    public internal(set) var list: TargetList?

    public init(quest: QuestState? = nil, list: TargetList? = nil) {
        self.quest = quest
        self.list = list
    }
}

/// The quest as `comm.quest` last described it. Field meanings follow the
/// reference package's handler (`aard_vi_review_buffers.xml`): `timer` and
/// `time` are minutes left on the quest, `wait` minutes until the next one.
public struct QuestState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        /// On a quest, the target alive.
        case hunting
        /// On a quest, the target not in its room or area (`targ: missing`).
        case missing
        /// The target is dead: return to the questmaster.
        case killed
        /// Not on a quest, and not yet allowed to ask for one.
        case waiting
        /// Free to ask for a quest.
        case ready
    }

    /// The quest's target as `start` or `status` named it.
    public struct Target: Sendable, Equatable {
        /// `targ`: "a jotun".
        public let mob: String
        /// "Thrivaldi's Cave".
        public let room: String
        /// The area's full name, "Jotunheim" (not its keyword).
        public let area: String

        public init(mob: String, room: String, area: String) {
            self.mob = mob
            self.room = room
            self.area = area
        }
    }

    public internal(set) var phase: Phase
    /// Kept through `killed` and `missing`; `nil` off a quest.
    public internal(set) var target: Target?
    /// When the quest times out, to the minute; on a quest only.
    public internal(set) var endsAt: Date?
    /// When the next quest can be asked for, to the minute; while waiting.
    public internal(set) var availableAt: Date?
    /// The packet that last changed it.
    public internal(set) var updatedAt: Date

    public init(
        phase: Phase,
        target: Target? = nil,
        endsAt: Date? = nil,
        availableAt: Date? = nil,
        updatedAt: Date
    ) {
        self.phase = phase
        self.target = target
        self.endsAt = endsAt
        self.availableAt = availableAt
        self.updatedAt = updatedAt
    }

    /// Whether you are on a quest.
    public var isOnQuest: Bool {
        phase == .hunting || phase == .missing || phase == .killed
    }
}

/// The campaign or GQ list S&D last published. S&D holds one list at a
/// time: on both a campaign and a GQ it is the list of whichever last
/// changed, and a GQ ending empties it until the next `cp check`. The model
/// mirrors that as S&D's behaviour.
public struct TargetList: Sendable, Equatable {
    public enum Activity: Sendable, Equatable {
        case campaign
        case globalQuest
        /// S&D is on neither, or hasn't decided yet (`none`, `init`).
        case none
    }

    /// The activity the targets belong to.
    public let activity: Activity
    /// S&D's own flags: you can be on both.
    public let onCampaign: Bool
    public let onGlobalQuest: Bool
    /// In S&D's order; `index` is what `xcp <index>` takes.
    public let targets: [SearchAndDestroyModel.Target]
    /// When S&D last published, whether or not anything changed.
    public internal(set) var publishedAt: Date

    public init(
        activity: Activity,
        onCampaign: Bool,
        onGlobalQuest: Bool,
        targets: [SearchAndDestroyModel.Target],
        publishedAt: Date
    ) {
        self.activity = activity
        self.onCampaign = onCampaign
        self.onGlobalQuest = onGlobalQuest
        self.targets = targets
        self.publishedAt = publishedAt
    }

    /// The list S&D's published model holds.
    public init(_ model: SearchAndDestroyModel, at date: Date) {
        let activity: Activity = switch model.activity {
        case "cp": .campaign
        case "gq": .globalQuest
        default: .none
        }
        self.init(
            activity: activity,
            onCampaign: model.playerOnCP,
            onGlobalQuest: model.playerOnGQ,
            targets: model.targets,
            publishedAt: date
        )
    }

    /// Whether `other` holds the same list, whenever each was published.
    func sameList(as other: TargetList?) -> Bool {
        guard let other else { return false }
        return activity == other.activity && onCampaign == other.onCampaign
            && onGlobalQuest == other.onGlobalQuest && targets == other.targets
    }
}
