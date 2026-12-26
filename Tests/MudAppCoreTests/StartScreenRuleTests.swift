import Foundation
@testable import MudAppCore
import MudCore
import Testing

/// The start screen is for an untouched install only (#127, D-153).
@Suite("Start screen rule")
struct StartScreenRuleTests {
    private let fresh = ProfileDocument.seeded.profiles

    @Test("Due on a fresh install, until a character has been in the game")
    func fresh_() {
        #expect(StartScreenRule.isDue(worlds: fresh, hasPlayed: false))
        #expect(!StartScreenRule.isDue(worlds: fresh, hasPlayed: true))
    }

    @Test("Not once anything was set up")
    func touched() {
        #expect(!StartScreenRule.isDue(worlds: [], hasPlayed: false))
        #expect(!StartScreenRule.isDue(worlds: fresh + fresh, hasPlayed: false))
        for edit in [
            { (world: inout WorldProfile) in world.autologin = Autologin(username: "Rowan") },
            { $0.port = 4000 },
            { $0.name = "Test" },
            { $0.autoconnect = true }
        ] {
            var world = fresh[0]
            edit(&world)
            #expect(!StartScreenRule.isDue(worlds: [world], hasPlayed: false))
        }
    }

    @Test("An updated app that has connected before has played; a new one hasn't")
    func earlierPlay() throws {
        for (key, expected) in [("starterButtonsSeeded.ABC", true), ("other", false)] {
            let name = "StartScreenRuleTests.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            defaults.set(true, forKey: key)
            StartScreenRule.adoptEarlierPlay(defaults)
            #expect(defaults.bool(forKey: StartScreenRule.hasPlayedKey) == expected)
        }
    }
}
