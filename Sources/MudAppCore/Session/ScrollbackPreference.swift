import Foundation
import MudCore

/// The scrollback line limit the user chose (Settings ▸ Scrollback), read at
/// launch to size the session's store.
public enum ScrollbackPreference {
    public static let key = "scrollbackLineLimit"
    public static let minimumLineCount = 100
    public static let maximumLineCount = 1_000_000

    public static var current: ScrollbackLimit {
        guard let stored = UserDefaults.standard.object(forKey: key) as? Int else {
            return .limited(ScrollbackLimit.defaultLineCount)
        }
        guard stored == 0 || minimumLineCount...maximumLineCount ~= stored else {
            return .limited(ScrollbackLimit.defaultLineCount)
        }
        return ScrollbackLimit(storedValue: stored)
    }
}
