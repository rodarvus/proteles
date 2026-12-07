import Foundation
@testable import MudCore
import Testing

/// Floor items (S0b item 7, #84; `docs/plans/S0B_ITEM7_PROPOSAL.md`). Every
/// fixture line is from a recording.
@Suite("Floor items")
struct FloorItemsTests {
    private func line(_ text: String, at seconds: TimeInterval = 0) -> Line {
        Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: seconds), text: text)
    }

    private typealias Change = ActionableStateTracker.Change

    private func block(
        _ tracker: inout ActionableStateTracker,
        _ texts: [String],
        at seconds: TimeInterval = 0
    ) -> Change {
        var change = Change()
        for text in ["{roomobjs}"] + texts + ["{/roomobjs}"] {
            change.merge(tracker.ingest(line(text, at: seconds)))
        }
        return change
    }

    // MARK: - Parsing

    @Test("count, flag letters and description; name qualities stay in the description")
    func parse() throws {
        let bough = try #require(FloorItem
            .parse("     (M)(G)(H)(N) A bough of the great forest heart lies here."))
        #expect(bough.count == 1)
        #expect(bough.flags == [.magical, .glowing, .humming, .nolocate])
        #expect(bough.description == "A bough of the great forest heart lies here.")
        let stack = try #require(FloorItem
            .parse("(27) (M) A bowl of salty pretzels sits here, ready to be eaten."))
        #expect(stack.count == 27)
        #expect(stack.flags == [.magical])
        let spaced = try #require(FloorItem.parse("( 2) (M) The corpse of a minotaur guard is lying here."))
        #expect(spaced.count == 2)
        #expect(spaced.isCorpse)
        let kept = try #require(FloorItem.parse("(K)(M)(G)(H)(N) A crystal core lies here."))
        #expect(kept.flags == [.kept, .magical, .glowing, .humming, .nolocate])
        let polished = try #require(FloorItem.parse(
            "(Polished) Your life's cord, silvery blue, attaches itself to your wrist."
        ))
        #expect(polished.flags.isEmpty)
        #expect(polished.description.hasPrefix("(Polished) Your life"))
        let enhanced = try #require(FloorItem.parse(
            "(M)(G)(H)(N) (Enhanced) These sinuous strands come directly from the undead."
        ))
        #expect(enhanced.flags.count == 4)
        #expect(enhanced.description.hasPrefix("(Enhanced) These"))
        let plain = try #require(FloorItem.parse("A golden key lies here."))
        #expect(plain.count == 1 && plain.flags.isEmpty)
        #expect(FloorItem.parse("   ") == nil)
    }

    @Test("corpses: any adjectives, commas included; decoration corpses aren't")
    func corpses() {
        for text in [
            "The corpse of a minotaur guard is lying here.",
            "The suffocated corpse of a Dra'ork elementalist lies here.",
            "The frazzled corpse of a winged murkmirth is here decaying.",
            "The shunned, strange-looking corpse of a maze crawler is here."
        ] {
            #expect(FloorKeyword.isCorpse(text), "\(text)")
            #expect(FloorItem(count: 1, flags: [], description: text).candidates == ["corpse"])
        }
        for text in [
            "A half-eaten corpse lies here, flies buzzing over it.",
            "A scale from a green dragon has been salvaged from its corpse.",
            "This corpse has been decapitated and looted.  "
                + "It looks like an adventurer you knew called Ragnar."
        ] {
            #expect(!FloorKeyword.isCorpse(text), "\(text)")
        }
        #expect(FloorKeyword.candidates("A half-eaten corpse lies here, flies buzzing over it.")
            .first == "corpse")
    }

    @Test("candidates: words out of decorations and possessives; none from dots")
    func words() {
        #expect(FloorKeyword.candidates("->) Lunar Shadows (<-") == ["shadows", "lunar"])
        #expect(FloorKeyword.candidates("It's just a rock.") == ["rock"])
        #expect(FloorKeyword.candidates("A large iron key rests on the ground here.") == [
            "key",
            "iron",
            "large"
        ])
        #expect(FloorKeyword.candidates("........................................").isEmpty)
        let dots = FloorItem(count: 1, flags: [], description: "........................................")
        #expect(FloorKeywordBook().resolve(dots, area: "aylor") == nil)
    }

    /// The 17 descriptions whose keywords the recordings prove (§2): a
    /// pickup joined to dinv's identify (`Keywords :`), a `get <word>` that
    /// worked with that line alone on the floor, or (the potion, §10) an
    /// identify of the item lying there. A candidate works when it's a prefix
    /// of a keyword, as the game matches.
    /// One proven description, its keywords, and the rank the first one that
    /// works holds among the candidates (`nil`: none works).
    struct Proven {
        let description: String
        let keywords: [String]
        let rank: Int?
    }

    static let proven: [Proven] = [
        Proven(
            description: "(Enhanced) These sinuous strands come directly from the undead.",
            keywords: ["enhanced", "strings", "undead"],
            rank: 1
        ),
        Proven(
            description: "A bough of the great forest heart lies here.",
            keywords: ["bough", "bough_fetch_throne"],
            rank: 2
        ),
        Proven(
            description: "A communal bowl of milk is here set out for the bathing cougresses.",
            keywords: ["bowl", "milk"],
            rank: 1
        ),
        Proven(
            description: "A dazzling ring lies here.",
            keywords: ["court", "ring", "unseelie"],
            rank: 1
        ),
        Proven(
            description: "A deadly plume of gas spirals here.",
            keywords: ["gas", "whip", "xyl_mosaic_item"],
            rank: 1
        ),
        Proven(
            description: "A fossilized spine is here.",
            keywords: ["spine"],
            rank: 1
        ),
        Proven(
            description: "A frond of kelp waves gently in the current.",
            keywords: ["kelp", "streamweed"],
            rank: 1
        ),
        Proven(
            description: "A rough map is here, sketchy at best, but it looks very old.",
            keywords: ["map"],
            rank: 1
        ),
        Proven(
            description: "A small patch of beautiful flowers grows here.",
            keywords: ["boquet", "flower", "flowers", "snapdragons"],
            rank: 1
        ),
        Proven(
            description: "A small piece of paper lies here forgotten.",
            keywords: ["paper"],
            rank: 1
        ),
        Proven(
            description: "A small stone lies here emanating a sense of mystique.",
            keywords: ["magic", "sigil", "stone"],
            rank: 1
        ),
        Proven(
            description: "A strange contraption lies here.",
            keywords: ["trap"],
            rank: nil
        ),
        Proven(
            description: "It's just a rock.",
            keywords: ["rock"],
            rank: 1
        ),
        Proven(
            description: "These sinuous strands come directly from the undead.",
            keywords: ["enhanced", "strings", "undead"],
            rank: 1
        ),
        Proven(
            description: "This broken bedframe sits on the floor in pieces.",
            keywords: ["bed", "bedframe", "broken"],
            rank: 1
        ),
        Proven(
            description: "This empty clay amphora has been tossed in a corner.",
            keywords: ["amphora", "clay", "empty", "jug"],
            rank: 1
        ),
        Proven(
            description: "This soft touch awaits you.",
            keywords: ["heal", "manor", "potion", "camo", "touch"],
            rank: 1
        )
    ]

    @Test("the proven keyword's rank: 15 of 17 first, 16 in the top three, 16 at all")
    func ranks() {
        var ranks: [Int?] = []
        for proven in Self.proven {
            let (description, keywords, expected) = (proven.description, proven.keywords, proven.rank)
            let candidates = FloorKeyword.candidates(description)
            let rank = candidates.firstIndex { word in keywords.contains { $0.hasPrefix(word) } }
                .map { $0 + 1 }
            #expect(rank == expected, "\(description): \(candidates)")
            ranks.append(rank)
        }
        #expect(ranks.count { $0 == 1 } == 15)
        #expect(ranks.count { ($0 ?? .max) <= 3 } == 16)
        #expect(ranks.count { $0 != nil } == 16)
    }

    @Test("recorded lines the first rule got wrong (§10): unlisted verbs, asides, levels, adverbs")
    func revisedRule() {
        let cases: [(String, [String])] = [
            // `awaits` isn't one of the listed verbs.
            ("This soft touch awaits you.", ["touch", "soft"]),
            // An aside between commas before the verb.
            ("A longsword, rosewood cross hilt gleaming, lies here.", ["longsword"]),
            ("Your life's cord, silvery blue, attaches itself to your wrist.", ["cord", "life"]),
            // A donation room lists short names with a level: never a number.
            ("a Welcoming Pamphlet (41)", ["pamphlet", "welcoming"]),
            ("gnarled staff [3/3] (58)", ["staff", "gnarled"]),
            // Plurals before a preposition or `of` stay nouns.
            ("An axe, made of bones from a defeated dragon, lies here.", ["axe"]),
            ("A complex series of ever changing geometric shapes floats here.", ["shapes", "series"]),
            // An adverb at the head moves to the end.
            ("A dagger slowly burns its way into the floor here.", ["dagger"]),
            ("A shield blocks your path.", ["shield"])
        ]
        for (description, expected) in cases {
            let candidates = FloorKeyword.candidates(description)
            #expect(Array(candidates.prefix(expected.count)) == expected, "\(description): \(candidates)")
        }
        #expect(FloorKeyword.candidates("A dagger slowly burns its way into the floor here.")
            .last == "slowly")
    }

    // MARK: - The book

    @Test("the player's name wins, then corpse, then the first candidate")
    func book() {
        var book = FloorKeywordBook()
        let key = FloorItem(count: 1, flags: [], description: "A strange contraption lies here.")
        let corpse = FloorItem(
            count: 1,
            flags: [],
            description: "The corpse of a minotaur guard is lying here."
        )
        #expect(book.resolve(key, area: "aylor") == .init(keyword: "contraption", source: .guess))
        #expect(book.resolve(corpse, area: "aylor") == .init(keyword: "corpse", source: .corpse))
        let set = book.setOverride("trap", for: "A STRANGE contraption lies here.", area: "aylor")
        #expect(set)
        #expect(book.resolve(key, area: "aylor") == .init(keyword: "trap", source: .player))
        #expect(book.resolve(key, area: "siege")?.source == .guess, "saved names are per area")
        #expect(book.resolve(key, area: nil)?.source == .guess)
        let unchanged = book.setOverride("trap", for: "a strange contraption lies here.", area: "aylor")
        #expect(!unchanged)
        let cleared = book.setOverride(" ", for: "a strange contraption lies here.", area: "aylor")
        #expect(cleared)
        #expect(book.overrides.isEmpty)
    }

    @Test("the store round-trips names through its own database, created on first save")
    func store() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("floor-keywords-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("FloorKeywords.db")
        let store = FloorKeywordOverrideStore(url: url)
        #expect(store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try store.save("trap", for: "A strange contraption lies here.", area: "aylor")
        try store.save("potion", for: "This glass vial is half-full of a bluish liquid.", area: "siege")
        #expect(store.load() == [
            "aylor": ["a strange contraption lies here.": "trap"],
            "siege": ["this glass vial is half-full of a bluish liquid.": "potion"]
        ])
        try store.save(nil, for: "THIS GLASS VIAL IS HALF-FULL OF A BLUISH LIQUID.", area: "siege")
        #expect(store.load() == ["aylor": ["a strange contraption lies here.": "trap"]])
    }

    // MARK: - The tracker

    @Test("unknown until a block; bound to the room; the heartbeat reports nothing")
    func tracker() throws {
        var tracker = ActionableStateTracker()
        #expect(tracker.state.floorItems == nil)
        _ = tracker.ingest(room: 12721, area: "mesolar")
        let first = block(&tracker, ["(M)(G)(H)(N) A bough of the great forest heart lies here."], at: 1)
        #expect(first.entities == [.floorItems])
        let floor = try #require(tracker.state.floorItems)
        #expect(floor.room == 12721 && floor.area == "mesolar")
        #expect(floor.since == Date(timeIntervalSince1970: 1))
        #expect(floor.items.first?.keyword == .init(keyword: "heart", source: .guess))
        #expect(floor.items.first?.candidates.prefix(2) == ["heart", "bough"])

        let heartbeat = block(&tracker, ["(M)(G)(H)(N) A bough of the great forest heart lies here."], at: 2)
        #expect(heartbeat.entities.isEmpty)
        #expect(tracker.state.floorItems?.since == Date(timeIntervalSince1970: 1))

        _ = tracker.ingest(room: 12722, area: "mesolar")
        let moved = block(&tracker, ["(M)(G)(H)(N) A bough of the great forest heart lies here."], at: 3)
        #expect(moved.entities == [.floorItems], "the same lines in another room are another list")
        let empty = block(&tracker, [], at: 4)
        #expect(empty.entities == [.floorItems])
        #expect(tracker.state.floorItems?.items.isEmpty == true, "seen and empty, not unknown")
    }

    @Test("ambiguity: a keyword another line could answer to")
    func ambiguity() throws {
        var tracker = ActionableStateTracker()
        _ = tracker.ingest(room: 1, area: "aylor")
        _ = block(&tracker, [
            "A golden key lies here.",
            "A dusty key is hidden here among many items.",
            "(M) A strange contraption lies here."
        ])
        var items = try #require(tracker.state.floorItems?.items)
        #expect(items.map { $0.keyword?.keyword } == ["key", "key", "contraption"])
        #expect(items.map(\.isAmbiguous) == [true, true, false])

        let named = tracker.setFloorKeywordOverride(
            "dusty",
            for: "A dusty key is hidden here among many items.",
            area: "aylor"
        )
        #expect(named.entities == [.keywords, .floorItems])
        items = try #require(tracker.state.floorItems?.items)
        #expect(items[1].keyword == .init(keyword: "dusty", source: .player))
        #expect(items.map(\.isAmbiguous) == [true, false, false], "`key` still answers to the dusty key")
    }

    @Test("a reset forgets the floor but keeps the book")
    func reset() {
        var tracker = ActionableStateTracker()
        _ = tracker
            .setFloorKeywordBook(
                FloorKeywordBook(overrides: ["aylor": ["a strange contraption lies here.": "trap"]])
            )
        _ = tracker.ingest(room: 1, area: "aylor")
        _ = block(&tracker, ["(M) A strange contraption lies here."])
        #expect(tracker.state.floorItems?.items.first?.keyword == .init(keyword: "trap", source: .player))
        tracker.reset()
        #expect(tracker.state.floorItems == nil)
        #expect(tracker.state.floorKeywords.overrides["aylor"] != nil)
    }
}
