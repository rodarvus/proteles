import Foundation
@testable import MudAppCore
import MudCore
import Testing

/// The scrollback limit read at launch: the user's choice, else the
/// platform's default (iOS keeps 5,000 lines; macOS 100,000).
@Suite("ScrollbackPreference")
struct ScrollbackPreferenceTests {
    private func defaults(_ stored: Int?) throws -> UserDefaults {
        let suite = "proteles-scrollback-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        if let stored { defaults.set(stored, forKey: ScrollbackPreference.key) }
        return defaults
    }

    @Test("No choice made: the platform default")
    func platformDefault() throws {
        #if os(iOS)
            let expected = 5000
        #else
            let expected = ScrollbackLimit.defaultLineCount
        #endif
        #expect(ScrollbackPreference.platformDefaultLineCount == expected)
        #expect(try ScrollbackPreference.current(in: defaults(nil)) == .limited(expected))
    }

    @Test("A valid choice wins; an out-of-range one falls back to the default")
    func storedChoice() throws {
        #expect(try ScrollbackPreference.current(in: defaults(20000)) == .limited(20000))
        #expect(try ScrollbackPreference.current(in: defaults(5))
            == .limited(ScrollbackPreference.platformDefaultLineCount))
    }
}
