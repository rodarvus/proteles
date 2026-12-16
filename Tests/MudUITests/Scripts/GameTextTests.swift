@testable import MudUI
import Testing

@Suite("Game text as typed")
struct GameTextTests {
    @Test("iOS's smart quotes and dashes go back to what was typed")
    func straightensSmartPunctuation() {
        #expect(GameText.straightened("cast ‘word of recall’ self") == "cast 'word of recall' self")
        #expect(GameText.straightened("say “hi”") == "say \"hi\"")
        #expect(GameText.straightened("a—b") == "a--b")
        #expect(GameText.straightened("plain 'text'") == "plain 'text'")
    }
}
