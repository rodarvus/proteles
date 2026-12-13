import Foundation
import MudCore

/// The scrollback line limit the user chose (Settings ▸ Scrollback), read at
/// launch to size the session's store.
public enum ScrollbackPreference {
    public static let key = "scrollbackLineLimit"
    public static let minimumLineCount = 100
    public static let maximumLineCount = 1_000_000

    /// The limit when the user hasn't chosen one. iOS keeps far less than
    /// macOS (I3, the user's call 2026-12-13): on a phone or iPad, tens of
    /// thousands of lines are neither practical to scroll nor useful, and the
    /// whole scrollback re-renders when the text size changes.
    public static var platformDefaultLineCount: Int {
        #if os(iOS)
            5000
        #else
            ScrollbackLimit.defaultLineCount
        #endif
    }

    public static var current: ScrollbackLimit {
        current(in: .standard)
    }

    static func current(in defaults: UserDefaults) -> ScrollbackLimit {
        guard let stored = defaults.object(forKey: key) as? Int else {
            return .limited(platformDefaultLineCount)
        }
        guard stored == 0 || minimumLineCount...maximumLineCount ~= stored else {
            return .limited(platformDefaultLineCount)
        }
        return ScrollbackLimit(storedValue: stored)
    }
}
