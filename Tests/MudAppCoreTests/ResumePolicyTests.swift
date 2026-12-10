import Foundation
@testable import MudAppCore
import MudCore
import Testing

/// What a launch does with the last session's breadcrumb (#42; iOS window,
/// I2 #96).
@Suite("ResumePolicy")
struct ResumePolicyTests {
    private let now = Date(timeIntervalSinceReferenceDate: 2_000_000)

    private func token(age: TimeInterval) -> ResumeToken {
        ResumeToken(worldID: UUID(), appVersion: "0.9.0", stamp: now.addingTimeInterval(-age))
    }

    @Test("macOS: two minutes resumes, older is a cold start")
    func afterRestart() {
        let policy = ResumePolicy.afterRestart
        #expect(policy.decide(taken: token(age: 60), now: now).restoresHistory)
        #expect(policy.decide(taken: token(age: 60), now: now).token != nil)
        let stale = policy.decide(taken: token(age: 600), now: now)
        #expect(stale.token == nil)
        #expect(!stale.restoresHistory)
    }

    @Test("iOS: within a day reconnects; older still restores the scrollback")
    func afterSuspension() {
        let policy = ResumePolicy.afterSuspension
        let recent = policy.decide(taken: token(age: 5 * 3600), now: now)
        #expect(recent.token != nil)
        #expect(recent.restoresHistory)
        let old = policy.decide(taken: token(age: 3 * 24 * 3600), now: now)
        #expect(old.token == nil)
        #expect(old.restoresHistory)
    }

    @Test("No breadcrumb (the last session ended on purpose): nothing either way")
    func noBreadcrumb() {
        for policy in [ResumePolicy.afterRestart, .afterSuspension] {
            let decision = policy.decide(taken: nil, now: now)
            #expect(decision.token == nil)
            #expect(!decision.restoresHistory)
        }
    }
}
