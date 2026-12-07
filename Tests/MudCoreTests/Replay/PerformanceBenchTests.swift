import Foundation
import GRDB
@testable import MudCore
import Testing

/// #59 measurement harness — NOT part of the normal suite. Run with:
///
///     PROTELES_BENCH=1 swift test --filter PerformanceBench
///
/// Replays a real recorded session (the largest `.jsonl` under
/// `~/Documents/Proteles/Recordings/`) and the live mapper DB to answer
/// the audit's B-items with numbers instead of theory:
///
/// - **B1** SoundEventClassifier.events(forLine:) — the 48-regex sweep an
///   unmuted soundpack pays per displayed line.
/// - **B3** Mapper.find()'s linear room-name scan vs the `rooms_lookup`
///   FTS table the imported Aardwolf.db already carries.
/// - **B4** the gag-reason string built per gagged line even when
///   transcript logging is off.
///
/// B2 (S&D shim-state probe) and B5 (output view) can't be measured
/// honestly off the live app; they get os_signpost markers instead and an
/// Instruments pass on a live combat session.
@Suite("PerformanceBench (#59)", .serialized, .enabled(if: benchEnabled))
struct PerformanceBenchTests {
    @Test("B1: classifier cost per line over a real session")
    func b1ClassifierCost() throws {
        let lines = try replayLargestRecording()
        try #require(!lines.isEmpty, "no recordings to replay")

        // Warm the regex cache, then measure several passes.
        for line in lines.prefix(500) {
            _ = SoundEventClassifier.events(forLine: line.text)
        }
        let passes = 5
        let clock = ContinuousClock()
        var fired = 0
        let elapsed = clock.measure {
            for _ in 0..<passes {
                for line in lines {
                    fired += SoundEventClassifier.events(forLine: line.text).count
                }
            }
        }
        let perLine = elapsed / (passes * lines.count)
        print("BENCH B1: \(lines.count) lines × \(passes) passes, \(fired) events fired")
        print("BENCH B1: \(perLine) per line; at 100 lines/s = \(perLine * 100) per second of combat")
    }

    @Test("B3: linear room-name scan vs rooms_lookup FTS on the live DB")
    func b3FindScanVsFTS() throws {
        let dbURL = realHome()
            .appendingPathComponent("Documents/Proteles/Databases/Aardwolf.db")
        try #require(
            FileManager.default.fileExists(atPath: dbURL.path), "no live Aardwolf.db"
        )
        var config = Configuration()
        config.readonly = true
        let queue = try DatabaseQueue(path: dbURL.path, configuration: config)

        // The in-memory shape Mapper.find() scans: every (uid, name).
        let rooms: [(uid: String, name: String)] = try queue.read { db in
            try Row.fetchAll(db, sql: "SELECT uid, name FROM rooms").map {
                (uid: $0["uid"] ?? "", name: $0["name"] ?? "")
            }
        }
        let queries = ["inn", "temple", "the dragon", "fountain square", "zzzznothing"]
        let clock = ContinuousClock()

        var scanHits = 0
        let scan = clock.measure {
            for query in queries {
                let needle = query.lowercased()
                scanHits += rooms.count { $0.name.lowercased().contains(needle) }
            }
        }

        var ftsHits = 0
        let fts = try queue.read { db in
            clock.measure {
                for query in queries {
                    let sql = "SELECT uid FROM rooms_lookup WHERE name MATCH ?"
                    ftsHits += (try? Row.fetchAll(db, sql: sql, arguments: [query]).count) ?? 0
                }
            }
        }
        print("BENCH B3: \(rooms.count) rooms, \(queries.count) queries")
        print("BENCH B3: linear scan \(scan) (\(scanHits) hits) vs FTS \(fts) (\(ftsHits) hits)")
        print("BENCH B3: per-find scan \(scan / queries.count) vs FTS \(fts / queries.count)")
    }

    @Test("B4: gag-reason string construction cost")
    func b4GagReasonCost() throws {
        let lines = try replayLargestRecording()
        try #require(!lines.isEmpty, "no recordings to replay")
        let clock = ContinuousClock()
        let passes = 5
        var sink = 0
        // The exact construction SessionController+Scripting does per gagged
        // line (interpolation included), with representative flag values.
        let elapsed = clock.measure {
            for _ in 0..<passes {
                for line in lines {
                    let reasons = [
                        true ? "script" : nil,
                        false ? "snd" : nil,
                        false ? "richexits" : nil,
                        true ? "blank" : nil,
                        false ? "wishprobe" : nil,
                        false ? "tag" : nil
                    ].compactMap(\.self).joined(separator: "+")
                    sink += "[\(reasons)] \(line.text)".count
                }
            }
        }
        let perLine = elapsed / (passes * lines.count)
        print("BENCH B4: \(perLine) per gagged line (sink \(sink))")
        print("BENCH B4: at 100 gagged lines/s = \(perLine * 100) per second")
    }
}

/// S0b item 1 (#84) — the actionable-state frame's per-line cost
/// (`docs/plans/S0B_ITEM1_PROPOSAL.md` §7). B6 is the A/B half: it touches
/// only `ScriptEngine.process`, so the same test runs on the control commit
/// (before the frame) and on the change. B6b measures the tracker alone and
/// exists only with the change.
@Suite("PerformanceBench — S0b state (#84)", .serialized, .enabled(if: benchEnabled))
struct StatePerformanceBenchTests {
    @Test("B6: ScriptEngine.process per line over a real session")
    func b6EngineProcessPerLine() async throws {
        let lines = try replayLargestRecording()
        try #require(!lines.isEmpty, "no recordings to replay")
        let engine = try ScriptEngine()
        for line in lines.prefix(2000) {
            _ = await engine.process(line)
        }
        let passes = 3
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0..<passes {
            for line in lines {
                _ = await engine.process(line)
            }
        }
        let perLine = (clock.now - start) / (passes * lines.count)
        print("BENCH B6: \(lines.count) lines × \(passes) passes, \(perLine) per line")
    }

    @Test("B6b: state tracker ingest per line, overall and per tag line")
    func b6bTrackerPerLine() throws {
        let lines = try replayLargestRecording()
        try #require(!lines.isEmpty, "no recordings to replay")
        let tagLines = lines.count { $0.text.utf8.first == UInt8(ascii: "{") }
        let passes = 10
        let clock = ContinuousClock()
        var changes = 0
        let elapsed = clock.measure {
            for _ in 0..<passes {
                var tracker = ActionableStateTracker()
                for line in lines where tracker.ingest(line).state {
                    changes += 1
                }
            }
        }
        // The fast path alone: the non-tag lines through a tracker that never
        // opens a block.
        let plain = lines.filter { $0.text.utf8.first != UInt8(ascii: "{") }
        var plainChanges = 0
        let plainElapsed = clock.measure {
            for _ in 0..<passes {
                var tracker = ActionableStateTracker()
                for line in plain where tracker.ingest(line).state {
                    plainChanges += 1
                }
            }
        }
        let perLine = elapsed / (passes * lines.count)
        let perPlainLine = plainElapsed / (passes * plain.count)
        // Everything above the fast path is charged to the tag lines.
        let perTagLine = (elapsed - plainElapsed) / (passes * max(tagLines, 1))
        print(
            "BENCH B6b: \(lines.count) lines (\(tagLines) tag lines) × \(passes) passes, \(changes) changes"
        )
        print("BENCH B6b: \(perLine) per line; whole session \(elapsed / passes)")
        print("BENCH B6b: \(perPlainLine) per non-tag line; \(perTagLine) per tag line (incl. block lines)")
        #expect(plainChanges == 0)
    }
}

/// S0b item 4 (#84) — B8: replacing a whole listing, per block
/// (`docs/plans/S0B_ITEM4_PROPOSAL.md` §8). Blocks are rare, so this guards
/// against a pathological cost rather than a per-line one. The sizes are the
/// corpus maxima: 387 carried rows, 535 in one bag.
@Suite("PerformanceBench — S0b items (#84)", .serialized, .enabled(if: benchEnabled))
struct ItemsPerformanceBenchTests {
    private func block(_ open: String, rows: Int, base: Int) -> [Line] {
        let body = (0..<rows).map { index in
            "\(base + index),NKMGH,@Ra potion of @Wsomething \(index % 7)@w,\(index % 201),8,0,-1,-1"
        }
        return ([open] + body + ["{/invdata}"]).map { Line(id: LineID(0), text: $0) }
    }

    @Test("B8: replace a 387-row carried list and a 535-row bag list")
    func b8ReplaceListing() {
        let carried = block("{invdata}", rows: 387, base: 3_900_000_000)
        let bag = block("{invdata 3629436877}", rows: 535, base: 3_800_000_000)
        let bagRow = Line(id: LineID(0), text: "3629436877,NKGH,a @YBag of @RAardwolf@w,291,11,1,-1,-1")
        var tracker = ActionableStateTracker()
        for line in [carried[0], bagRow, carried[carried.count - 1]] {
            _ = tracker.ingest(line)
        }
        let passes = 200
        let clock = ContinuousClock()
        for (name, lines) in [("carried", carried), ("bag", bag)] {
            let elapsed = clock.measure {
                for _ in 0..<passes {
                    for line in lines {
                        _ = tracker.ingest(line)
                    }
                }
            }
            print("BENCH B8: \(name) \(lines.count - 2) rows: \(elapsed / passes) per block, "
                + "\(elapsed / (passes * lines.count)) per line")
        }
    }
}

/// S0b item 5 (#84) — B9: replacing the spell book, per block
/// (`docs/plans/S0B_ITEM5_PROPOSAL.md` §8). The sizes are the corpus's: a
/// full list is always 619 rows with 57 recoveries after it, and a learned
/// list at most 430.
@Suite("PerformanceBench — S0b spells (#84)", .serialized, .enabled(if: benchEnabled))
struct SpellsPerformanceBenchTests {
    private func block(_ open: String, close: String, rows: [String]) -> [Line] {
        ([open] + rows + [close]).map { Line(id: LineID(0), text: $0) }
    }

    @Test("B9: replace a 619-row full list with its recoveries, and a 430-row learned list")
    func b9ReplaceBook() {
        let spellRows = (0..<619).map { index in
            let seconds = index % 3 == 0 ? 1200 : 0
            return "\(index),spell number \(index % 97),\(index % 6),\(seconds),\(index % 101),-1,1"
        }
        let recoveryRows = (0..<57).map { "\($0),Recovery \($0),0" }
        let full = block("{spellheaders hsp}", close: "{/spellheaders}", rows: spellRows)
            + block("{recoveries hsp}", close: "{/recoveries}", rows: recoveryRows)
        let learned = block(
            "{spellheaders learned}",
            close: "{/spellheaders}",
            rows: Array(spellRows.prefix(430))
        )
        var tracker = ActionableStateTracker()
        let passes = 200
        let clock = ContinuousClock()
        for (name, lines) in [("full + recoveries", full), ("learned", learned)] {
            let elapsed = clock.measure {
                for _ in 0..<passes {
                    for line in lines {
                        _ = tracker.ingest(line)
                    }
                }
            }
            print("BENCH B9: \(name) \(lines.count) lines: \(elapsed / passes) per list, "
                + "\(elapsed / (passes * lines.count)) per line")
        }
    }
}

/// S0b item 7 (#84) — B10: a `{roomobjs}` block, per block
/// (`docs/plans/S0B_ITEM7_PROPOSAL.md` §7). A new list is parsed and every
/// item's candidates derived; the heartbeat's identical block is recognised
/// by its lines and skipped. Sizes: a typical 3-line floor and a 46-line one
/// (the largest recorded beside a floor `get`).
@Suite("PerformanceBench — S0b floor (#84)", .serialized, .enabled(if: benchEnabled))
struct FloorPerformanceBenchTests {
    private static let shapes = [
        "(M)(G)(H)(N) A bough of the great forest heart lies here.",
        "( 2) (M) The corpse of a minotaur guard is lying here.",
        "A dusty key is hidden here among many items.",
        "(Polished) Your life's cord, silvery blue, attaches itself to your wrist."
    ]

    private func block(_ size: Int, variant: Int) -> [Line] {
        let body = (0..<size).map { "\(Self.shapes[$0 % Self.shapes.count]) \(variant)-\($0)" }
        return (["{roomobjs}"] + body + ["{/roomobjs}"]).map { Line(id: LineID(0), text: $0) }
    }

    @Test("B10: a changed floor list of 3 and 46 lines, and a repeated one")
    func b10FloorBlock() {
        let passes = 2000
        let clock = ContinuousClock()
        for size in [3, 46] {
            let blocks = [block(size, variant: 0), block(size, variant: 1)]
            var tracker = ActionableStateTracker()
            _ = tracker.ingest(room: 1, area: "aylor")
            let changed = clock.measure {
                for pass in 0..<passes {
                    for line in blocks[pass % 2] {
                        _ = tracker.ingest(line)
                    }
                }
            }
            let repeated = clock.measure {
                for _ in 0..<passes {
                    for line in blocks[0] {
                        _ = tracker.ingest(line)
                    }
                }
            }
            print("BENCH B10: \(size) lines: \(changed / passes) per changed block, "
                + "\(repeated / passes) per repeated block")
        }
    }
}

/// Env gate so the normal suite (and CI) never pays for the bench.
private var benchEnabled: Bool {
    ProcessInfo.processInfo.environment["PROTELES_BENCH"] != nil
}

/// The user's actual home — NOT ProtelesPaths, which redirects to a temp
/// sandbox under the test runner (#45). Read-only access to real data.
private func realHome() -> URL {
    URL(fileURLWithPath: NSHomeDirectory())
}

/// Replay the largest recording's bytes through a LinePipeline and return
/// the rendered lines (what onLine/the classifier actually sees).
private func replayLargestRecording() throws -> [Line] {
    let recordings = realHome().appendingPathComponent("Documents/Proteles/Recordings")
    let jsonls = (try? FileManager.default.contentsOfDirectory(
        at: recordings, includingPropertiesForKeys: [.fileSizeKey]
    ))?.filter { $0.pathExtension == "jsonl" } ?? []
    let largest = jsonls.max { lhs, rhs in
        let left = (try? lhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let right = (try? rhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return left < right
    }
    guard let largest else { return [] }
    let replayer = try SessionReplayer(url: largest)
    var pipeline = LinePipeline()
    let output = try replayer.replay(into: &pipeline)
    print("BENCH: replayed \(largest.lastPathComponent): \(output.lines.count) lines, "
        + "\(replayer.totalByteCount) bytes, \(Int(replayer.duration))s of session")
    return output.lines
}
