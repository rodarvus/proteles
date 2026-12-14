@testable import MudCore
import Testing

/// The iOS field's word-completion cycle (I4, #98): build, step, wrap, end.
@Suite("CompletionCycle")
struct CompletionCycleTests {
    private let vocabulary = CompletionVocabulary(
        contextWords: ["Galadon", "gargoyle"],
        recentWords: ["galleon"],
        verbs: ["get", "give", "gossip"]
    )

    @Test("The first step shows the best match and keeps the text before the word")
    func firstStep() {
        var cycle = CompletionCycle()
        #expect(cycle.step(forward: true, line: "tell ga", vocabulary: vocabulary) == "tell Galadon")
        #expect(cycle.isActive)
        #expect(cycle.current == "tell Galadon")
    }

    @Test("Further steps walk the candidates and wrap both ways")
    func stepping() {
        var cycle = CompletionCycle()
        let all = CompletionCycle.candidates(for: "tell ga", vocabulary: vocabulary)
        #expect(all == ["tell Galadon", "tell gargoyle", "tell galleon"])
        _ = cycle.step(forward: true, line: "tell ga", vocabulary: vocabulary)
        #expect(cycle.step(forward: true, line: "ignored", vocabulary: vocabulary) == "tell gargoyle")
        #expect(cycle.step(forward: true, line: "ignored", vocabulary: vocabulary) == "tell galleon")
        #expect(cycle.step(forward: true, line: "ignored", vocabulary: vocabulary) == "tell Galadon")
        #expect(cycle.step(forward: false, line: "ignored", vocabulary: vocabulary) == "tell galleon")
    }

    @Test("Starting backwards shows the last candidate")
    func backwardsStart() {
        var cycle = CompletionCycle()
        #expect(cycle.step(forward: false, line: "tell ga", vocabulary: vocabulary) == "tell galleon")
    }

    @Test("Nothing to complete: no cycle starts")
    func nothingToComplete() {
        var cycle = CompletionCycle()
        #expect(cycle.step(forward: true, line: "tell ", vocabulary: vocabulary) == nil)
        #expect(cycle.step(forward: true, line: "tell zz", vocabulary: vocabulary) == nil)
        #expect(cycle.step(forward: true, line: "", vocabulary: vocabulary) == nil)
        #expect(!cycle.isActive)
    }

    @Test("Verbs complete only as the first word")
    func verbs() {
        #expect(CompletionCycle.candidates(for: "go", vocabulary: vocabulary).contains("gossip"))
        #expect(!CompletionCycle.candidates(for: "say go", vocabulary: vocabulary).contains("say gossip"))
    }

    @Test("Ending reports whether a cycle was active, and the next step starts afresh")
    func ending() {
        var cycle = CompletionCycle()
        #expect(cycle.end() == false)
        _ = cycle.step(forward: true, line: "tell ga", vocabulary: vocabulary)
        #expect(cycle.end() == true)
        #expect(cycle.current == nil)
        #expect(cycle.step(forward: true, line: "get ga", vocabulary: vocabulary) == "get Galadon")
    }
}
