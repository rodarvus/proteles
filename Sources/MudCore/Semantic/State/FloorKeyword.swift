import Foundation

/// Keyword candidates for an item on the floor, from its long description
/// (S0b item 7, #84; `docs/plans/S0B_ITEM7_PROPOSAL.md` §2–§3, §10).
///
/// The recordings settle what *doesn't* work: ``ConsiderKeyword``'s mob rule
/// (first and last word) found no keyword on any of 10 joined pickups, since
/// it reads a name and this is a sentence. No single word is reliable
/// either. But a keyword is usually *somewhere* in the description, so the
/// result is an ordered list, best first, and a lens offers the rest when
/// the first fails.
///
/// The order: the sentence's subject is the words before its first verb
/// (`A small stone` | `lies here…`). Its last word comes first (the head
/// noun: `stone`), then the last word before an `of` (`bough` in `A bough
/// of the great forest heart`), then the rest of the subject right to left,
/// then the other words in order. Stop words, fillers (`here`, `ground`),
/// the verbs and plain numbers (a donation room's `(41)` level) are never
/// candidates. Words are whole: the game takes a typed word as a prefix of a
/// keyword, so a whole word only fails where a prefix would too.
///
/// A verb is one of ``verbs`` (the commonest in the corpus's floor lines,
/// with their other forms), or an unlisted `-s` word after the subject
/// that is followed by a pronoun, `here`, an article or an `-ly` adverb
/// (`This soft touch awaits you.`, `A plume of gas spirals here.`).
/// Prepositions and `of` don't count as followers, so plurals (`bones from`,
/// `series of`) stay in the subject. An aside between two commas before the
/// verb is skipped (`A longsword, rosewood cross hilt gleaming, lies here.`
/// → `longsword`). An adverb at the head (`A dagger slowly burns…`) moves to
/// the end.
///
/// On the 17 descriptions whose keywords the recordings prove, the keyword
/// is the first candidate for 15, in the top three for 16, and absent for
/// one (`A strange contraption`, keyword `trap`).
public enum FloorKeyword {
    /// Words that end the subject.
    static let verbs: Set<String> = [
        "lies", "lie", "lay", "lays", "lying", "is", "are", "was", "were", "be", "been", "has", "have", "had",
        "sits", "sit", "sitting", "stands", "stand", "rests", "rest", "resting", "hangs", "hang",
        "floats", "float", "grows", "grow", "sparkles", "glows", "shines", "gleams", "glitters", "hovers",
        "looks", "seems", "waits", "waiting", "can", "could", "will", "would"
    ]

    /// Words that are never a keyword.
    static let fillers: Set<String> = [
        "here", "there", "ground", "floor", "this", "these", "that", "those", "it", "its", "you", "your",
        "their", "his", "her", "to", "in", "on", "from", "with", "for", "up", "out", "into", "by", "at", "as",
        "about", "over", "through", "around", "before", "against", "but", "all", "not", "just", "very",
        "someone", "one", "many", "off", "like", "near", "upon", "under", "within", "away", "nearby"
    ]

    /// Words that, following an unlisted `-s` word, mark it as a verb.
    static let verbFollowers: Set<String> = [
        "you", "your", "here", "there", "it", "its", "this", "these", "that", "those",
        "itself", "himself", "herself", "themselves", "a", "an", "the", "some",
        "off", "up", "out", "away", "down", "about", "around"
    ]

    /// A comma, kept as a token so an aside can be found.
    private static let comma = ","

    /// Candidates for `description`, best first, each once.
    public static func candidates(_ description: String) -> [String] {
        let tokens = Self.tokens(description)
        let words = tokens.filter { $0 != comma }
        let subject = Self.subject(tokens, words: words).filter { $0 != comma }
        let subjectWords = subject.filter(isCandidate)
        var ordered: [String] = []
        if let head = subjectWords.last { ordered.append(head) }
        if let of = subject.firstIndex(of: "of"), let before = subject[..<of].last(where: isCandidate) {
            ordered.append(before)
        }
        ordered += subjectWords.reversed()
        ordered += words.filter(isCandidate)
        var seen = Set<String>()
        ordered = ordered.filter { seen.insert($0).inserted }
        if let head = ordered.first, ordered.count > 1, isAdverb(head) {
            ordered.append(ordered.removeFirst())
        }
        return ordered
    }

    /// The tokens before the first verb, without an aside between the first
    /// two commas (when a candidate word comes before the first).
    private static func subject(_ tokens: [String], words: [String]) -> [String] {
        let end = words.indices.first { isVerb(words, at: $0) } ?? words.endIndex
        var seenWords = 0
        var cut = tokens.endIndex
        for (index, token) in tokens.enumerated() where token != comma {
            if seenWords == end {
                cut = index
                break
            }
            seenWords += 1
        }
        var subject = Array(tokens[..<cut])
        let commas = subject.indices.filter { subject[$0] == comma }
        if commas.count >= 2, subject[..<commas[0]].contains(where: isCandidate) {
            subject.removeSubrange(commas[0]...commas[1])
        }
        return subject
    }

    /// One of ``verbs``, or an unlisted `-s` word after a candidate and
    /// before one of ``verbFollowers`` or an `-ly` word.
    private static func isVerb(_ words: [String], at index: Int) -> Bool {
        let word = words[index]
        if verbs.contains(word) { return true }
        guard index > 0, index + 1 < words.count, word.count >= 4, word.hasSuffix("s"), !word.hasSuffix("ss"),
              words[..<index].contains(where: isCandidate)
        else { return false }
        let next = words[index + 1]
        return verbFollowers.contains(next) || next.hasSuffix("ly")
    }

    /// An adverb: six or more letters ending `-ly`, not `-fly` (`slowly`,
    /// `especially`; not `dragonfly`, `jelly`). In the corpus, about 30
    /// head words are adverbs like these and 6 are nouns ending `-ly`.
    private static func isAdverb(_ word: String) -> Bool {
        word.count >= 6 && word.hasSuffix("ly") && !word.hasSuffix("fly")
    }

    /// `The [adjectives] corpse of …`: up to three adjectives, which may
    /// carry a comma (`The shunned, strange-looking corpse of a maze
    /// crawler is here.`). Decoration items that only mention a corpse (`A
    /// half-eaten corpse lies here…`) don't match; their candidates lead
    /// with `corpse` anyway.
    public static func isCorpse(_ description: String) -> Bool {
        let text = description.lowercased()
        guard text.hasPrefix("the "), let corpse = text.range(of: "corpse of "),
              corpse.upperBound < text.endIndex else { return false }
        let adjectives = text[text.index(text.startIndex, offsetBy: 4)..<corpse.lowerBound]
            .split(separator: " ")
        return adjectives.count <= 3 && adjectives.allSatisfy { word in
            let word = word.hasSuffix(",") ? word.dropLast() : word
            return !word.isEmpty && word.allSatisfy { $0.isLetter || $0 == "'" || $0 == "-" }
        }
    }

    /// Lowercased words and commas: possessive `'s` dropped, then split on
    /// anything that isn't a letter or digit (`..Golden.Grain.of.Sand..`,
    /// `->) Lunar Shadows (<-` and `luke-warm` all yield words), each comma
    /// kept as its own token.
    static func tokens(_ description: String) -> [String] {
        let text = Array(description.lowercased())
        var tokens: [String] = []
        var word = ""
        var index = 0
        while index < text.count {
            let character = text[index]
            if isPossessive(text, at: index) {
                index += 2
                continue
            }
            if character.isLetter || character.isNumber {
                word.append(character)
            } else {
                if !word.isEmpty { tokens.append(word) }
                word = ""
                if character == "," { tokens.append(comma) }
            }
            index += 1
        }
        if !word.isEmpty { tokens.append(word) }
        return tokens
    }

    /// A possessive `'s` (or `’s`) at `index`, not followed by a letter.
    private static func isPossessive(_ text: [Character], at index: Int) -> Bool {
        guard text[index] == "'" || text[index] == "’", index + 1 < text.count, text[index + 1] == "s"
        else { return false }
        return index + 2 == text.count || !text[index + 2].isLetter
    }

    private static func isCandidate(_ word: String) -> Bool {
        word.count > 1 && !word.allSatisfy(\.isNumber) && !ConsiderKeyword.omit.contains(word)
            && !fillers.contains(word) && !verbs.contains(word)
    }
}
