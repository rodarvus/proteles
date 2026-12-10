import Foundation
import MudCore

/// How a launch treats the breadcrumb a session leaves while connected (#42):
/// how old it may be and still reconnect by itself, and whether an older one
/// still brings the last scrollback back.
public struct ResumePolicy: Sendable, Equatable {
    /// A breadcrumb at most this old reconnects by itself.
    public var maxAge: TimeInterval
    /// Whether an older breadcrumb (the session ended while connected, but
    /// too long ago) still restores the last scrollback, without reconnecting.
    public var restoresStaleHistory: Bool

    public init(maxAge: TimeInterval, restoresStaleHistory: Bool) {
        self.maxAge = maxAge
        self.restoresStaleHistory = restoresStaleHistory
    }

    /// What a launch does with the breadcrumb it `taken`: the token to resume
    /// (reconnect) with, if any, and whether to restore the last scrollback.
    public func decide(taken: ResumeToken?, now: Date) -> (token: ResumeToken?, restoresHistory: Bool) {
        let token = taken.flatMap { $0.isFresh(now: now, maxAge: maxAge) ? $0 : nil }
        return (token, token != nil || (taken != nil && restoresStaleHistory))
    }

    /// macOS: a relaunch straight after a restart (a Sparkle update, a crash,
    /// a quick quit) picks up where it was; anything older is a cold start.
    public static let afterRestart = ResumePolicy(maxAge: 120, restoresStaleHistory: false)

    /// iOS (I2, #96): iOS kills a suspended app whenever it likes, so a
    /// relaunch within a day reconnects by itself, and any relaunch after a
    /// session that ended while connected brings the scrollback back.
    public static let afterSuspension = ResumePolicy(maxAge: 24 * 3600, restoresStaleHistory: true)
}
