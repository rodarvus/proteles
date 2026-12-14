@testable import MudAppCore
import MudCore
import Testing

/// The completion vocabulary both apps share (I4, #98), pinned to what the
/// macOS `ContentView` assembled before the move.
@Suite("CompletionVocabularyBuilder")
struct CompletionVocabularyBuilderTests {
    @Test("Group members are context and directed-channel recipients")
    func players() {
        let vocabulary = CompletionVocabularyBuilder.build(.init(groupMembers: ["Liasemus", "Zhalut"]))
        #expect(vocabulary.contextWords.prefix(2) == ["Liasemus", "Zhalut"])
        #expect(vocabulary.playerWords == ["Liasemus", "Zhalut"])
        #expect(vocabulary.completions(inLine: "tell zh", caret: 7) == ["Zhalut"])
    }

    @Test("Room-name words of three letters or more join the context")
    func roomWords() {
        let vocabulary = CompletionVocabularyBuilder.build(.init(roomName: "The Grand City of Aylor"))
        #expect(vocabulary.contextWords.contains("Grand"))
        #expect(vocabulary.contextWords.contains("Aylor"))
        #expect(!vocabulary.contextWords.contains("of"))
    }

    @Test("Verbs: bundled first, then aliases and plugin verbs, deduped ignoring case")
    func verbs() {
        let vocabulary = CompletionVocabularyBuilder.build(.init(aliasVerbs: ["xcp", "LOOK", "zzalias"]))
        #expect(vocabulary.verbs.starts(with: CompletionVocabularyBuilder.completionVerbs))
        #expect(vocabulary.verbs.contains("xcp"))
        #expect(vocabulary.verbs.contains("zzalias"))
        #expect(vocabulary.verbs.filter { $0.lowercased() == "look" }.count == 1)
    }

    @Test("Exits expand to direction names; spells, areas and items are argument sources")
    func argumentSources() {
        let vocabulary = CompletionVocabularyBuilder.build(.init(
            exits: ["n", "se", "portal"],
            areaKeys: ["aylor"],
            itemKeywords: ["sword"]
        ))
        #expect(Set(vocabulary.argumentSources[.exit] ?? []) == ["north", "southeast", "portal"])
        #expect(vocabulary.argumentSources[.spell] == AardwolfSpells.all)
        #expect(vocabulary.argumentSources[.area] == ["aylor"])
        #expect(vocabulary.argumentSources[.item] == ["sword"])
    }

    @Test("No exits: no exit source")
    func noExits() {
        #expect(CompletionVocabularyBuilder.build(.init()).argumentSources[.exit] == nil)
    }

    @Test("Recent output words are harvested, newest first")
    func recentWords() {
        let vocabulary = CompletionVocabularyBuilder.build(.init(recentLines: ["a goblin", "a dragon"]))
        #expect(vocabulary.recentWords.first == "dragon")
        #expect(vocabulary.recentWords.contains("goblin"))
    }
}
