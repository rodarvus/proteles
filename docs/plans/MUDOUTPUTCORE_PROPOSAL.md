# Extract `MudOutputCore` (proposal)

> **Status: built and live-verified 2026-12-09** (Q1–Q4 as recommended). Tracking: #108.

## 1. Scope, verbatim

D-131 (2):

> **The `MudOutputCore` extraction moves out of I3 to before I0b**, as a
> macOS release with a measurement plan against a same-day Release control,
> because I1's first view needs its styling and eviction.

`IOS_PORT_PLAN.md` §4b:

> The SGR, `@` and HTML encoders, `AttributedStringBuilder`, the style
> attributes, and `RenderCoordinator`'s eviction, anchoring and coalescing
> algorithms move out of `MudOutputView_macOS` (§3 item 2), and the macOS
> view runs on them with no change in behaviour. It ships as an ordinary
> macOS release. This is the macOS render hot path, so it needs a
> measurement plan against a same-day Release control before it starts.

§3 item 2 describes the target as "platform-neutral … shared by both
output views, unit-tested without a window."

### My reading

This step moves code into a new SwiftPM target that builds for macOS and
iOS. It adds no iOS view and no new behaviour. The macOS output view
keeps working exactly as today, on top of the moved code. Done means:

- the core builds and its tests pass on the iOS simulator;
- the macOS view is unchanged to the player;
- render cost is unchanged, measured against a same-day control.

## 2. What the code says

`MudOutputView_macOS` is 21 files (3.4k lines). Every one is wrapped in
`#if os(macOS)` and imports AppKit, but the coupling is uneven:

| File | Real platform coupling | Verdict |
|---|---|---|
| `SGREncoder`, `HTMLEncoder`, `AardwolfCodeEncoder` | None: they read `NSAttributedString` (Foundation) and `StyleAttributes` | Move as they are |
| `ProtelesStyleAttribute` (+ `.protelesStyle` key) | None: `NSObject` + `NSCopying` | Move as it is |
| `RenderEventInbox` (the coalescing buffer), `RenderFrameStats` | None: Foundation | Move as they are |
| `AttributedStringBuilder`, `NSColor+RGB` | `NSFont`, `NSColor`, `NSFontDescriptor`, and `.toolTip` (macOS-only) | Move, with platform type aliases (§4) |
| `RenderCoordinator` (590 lines) | **Mixed.** The line FIFO, deferred eviction batching (#65), tail-line buffer, `removedTail`/`limitChanged` handling and the `NSTextStorage` edits are platform-free, because `NSTextStorage` exists in UIKit too. Scrolling, the live-tail text view, health snapshots and the frame ticker's view lookups are AppKit. | Split: the document half moves, the view half stays |
| `TextViewportProbe` (anchor capture/restore) | **Mixed.** Mapping a line ID to a UTF-16 offset (and back, with clamping) is pure. Finding the top visible line uses `NSTextView`/`NSScrollView` geometry. | Split: the span math moves, the geometry stays |
| `MudTextView`, `MudOutputView`, `SplitOutputContainer`, `MudOutputFindBar`, the scroll view and wheel files, `RenderCoordinator+ScrollState`, `TextViewportProbe+Paging`, `+Geometry` | AppKit throughout | Stay |

Outside the target:

- The app reads only `RenderFrameStats`, in `ContentView+Diagnostics` (the
  `render: … arrival→paint` note).
- Five test files (the builder, the three encoders, hyperlinks) use no
  window or text view, so they can run on iOS.

## 3. What changes

**A new target, `MudOutputCore`.** It depends on MudCore and Collections,
has no `#if os(macOS)` wrapper, and is a library product. It holds:

1. **The encoders**, unchanged: `SGREncoder`, `HTMLEncoder`,
   `AardwolfCodeEncoder`.
2. **The style attribute**, unchanged: `ProtelesStyleAttribute` and
   `NSAttributedString.Key.protelesStyle`.
3. **`AttributedStringBuilder`**, over `PlatformFont`/`PlatformColor` (§4).
   The `RGB` → colour initialiser moves with it. Two small platform
   islands:
   - the ligature-off font features, whose descriptor keys differ by
     platform;
   - `.toolTip` for a link's hint, macOS only. iOS has no tooltip, and what
     a hint becomes there is I3's call.
4. **`RenderedDocument`**, the document half of `RenderCoordinator`, as a
   struct with mutating methods:
   - the `(LineID, utf16Length)` FIFO;
   - deferred eviction with `evictionBatch` (#65);
   - the tail-line buffer;
   - `apply(_ events:, to storage: NSTextStorage) -> FlushMutation`,
     `appendRenderedLine`, `removeTail`, `trimEvictionBacklog` and the
     snapshot render.

   It keeps the same `PerformanceProbe` phase names
   (`main-output.storage-edit`, `main-output.eviction-trim`,
   `main-output.snapshot`), so transcripts read the same before and after.
5. **The coalescing feed**, `OutputFeed`:
   - the atomic `eventsWithSnapshot()`;
   - the **detached** drain into the inbox, which is the #42/#65 lesson: a
     main-actor drain trickles a resume backlog one line per frame;
   - the frame ticker that calls back to flush.

   It's about 40 lines, and it's the part iOS would otherwise have to
   relearn.
6. **The anchor span math**:
   - `RenderedLineSpan` and `OutputViewportAnchor`;
   - a small `RenderedLineIndex`: the line at a UTF-16 offset, the offset of
     a line ID, and the clamp.

   The TextKit geometry that feeds it stays in `TextViewportProbe`.
7. **`RenderEventInbox`** and **`RenderFrameStats`**, unchanged.

**What stays in `MudOutputView_macOS`.** `RenderCoordinator` becomes the
AppKit shell over a `RenderedDocument` and an `OutputFeed`. It keeps
scrolling, follow-tail and review modes, anchor capture and restore
geometry, the live-tail text view, health snapshots and the signposts.
Everything in the "Stay" row is untouched.

**Package and project:**

- `Package.swift`: a `MudOutputCore` target and product, and a
  `MudOutputCoreTests` test target. `MudOutputView_macOS` gains a
  dependency on `MudOutputCore`.
- `project.yml`: the app links the `MudOutputCore` product.
  `ContentView+Diagnostics` adds `import MudOutputCore`.
- **The `MudCore-iOS` scheme gains `MudOutputCore` and
  `MudOutputCoreTests`**, so the core is checked on the iOS simulator from
  this commit on, as I0a did for MudCore (Q3).

**Tests:**

- The five window-free test files move to `MudOutputCoreTests`, edited only
  where they name `NSFont`/`NSColor`.
- New `RenderedDocument` tests against a bare `NSTextStorage`. Today these
  paths are only reached through an `NSTextView`:
  - append separators (no trailing paragraph);
  - eviction deferred until a full batch, then one trim;
  - `limitChanged` forcing a trim;
  - `removedTail`, including the separator fix-up;
  - the FIFO staying in step with the store's eviction order;
  - the tail buffer's cap.
- `RenderedLineIndex` tests: offsets at line boundaries, an unknown ID, the
  clamp.
- The window-bound tests (`RenderCoordinatorRebuildTests`,
  `ScrollStabilizationTests`, the soak bench, the spike) stay and must pass
  unchanged. They are the "no change in behaviour" check on macOS.

## 4. Options

**How the builder becomes platform-neutral.**

- **A. Platform type aliases (recommended).** `PlatformFont` is `NSFont` or
  `UIFont`, and `PlatformColor` is `NSColor` or `UIColor`, chosen with
  `#if canImport(AppKit)`. It's one source compiled per platform: no
  runtime cost, and the macOS call sites don't change.
- **B. A platform-neutral intermediate** (Swift `AttributedString`, or a
  run list) that each platform converts. *Rejected:* it adds a conversion
  per line on the hot path, and it changes the type the encoders read for
  copy-with-colour.
- **C. A font/colour provider protocol.** *Rejected:* the builder would be
  generic across a module boundary, so its per-line calls go unspecialised
  unless much of it is made `@inlinable`. That's more abstraction than two
  type aliases.

**How much of `RenderCoordinator` to move.**

- **The document half plus the feed (recommended)**, as above.
- *Rejected:* moving scrolling and anchor geometry behind a protocol now.
  iOS scrolling (`UIScrollView`, no clip view, no wheel) is I3's design.
  Abstracting it before an iOS view exists is guessing the shape.
- *Rejected:* the encoders and builder only. That leaves eviction and
  coalescing, the two things the #65 arc paid for, to be rewritten for
  iOS, and they're what the plan names.

**The chat log's copy.** MudUI's chat panel has its own parallel builder
and anchor code (`ChatAttributedStringBuilder`, `ChatLogViewportAnchor`,
`ChatTextStorageUpdater`). Folding it onto the core is natural, but it's a
second hot path with its own tests and no iOS consumer until I5.
**Recommended: leave it** (Q4).

## 5. What does not change

- Player-visible behaviour on macOS, including:
  - copy-with-colour (SGR, `@` and HTML);
  - link clicks and tooltips;
  - the live-tail split;
  - follow-tail and review scrolling;
  - eviction at the cap;
  - fonts and ligature stripping.
- The work done per line and per frame. The same code runs in a different
  module.
- `ScrollbackStore`, `ScrollbackEvent`, `Line` and everything else in
  MudCore.
- The chat log (Q4), MudUI and the app, apart from one import and one
  linked product.
- Transcript formats and probe phase names.

## 6. Impact and measurement

**What could regress:**

- render cost, if a call that used to inline within one module no longer
  does across two;
- eviction or anchor bookkeeping, if the split changes when the FIFO and
  the text storage update relative to the scroll capture (the
  capture-before-apply order in `flushPending` must hold);
- copy-with-colour, if `.protelesStyle` lookups change identity across
  modules.

**Measurement plan (before code):**

1. **Offline: `DocumentSizeSoakBench`** (`PROTELES_BENCH=1`), which drives
   the production `RenderCoordinator` through a real `NSTextView` at 5k,
   10k, 25k and 50k lines with eviction active. Run it in Release
   (`-c release`) on the control (this proposal's parent commit) and on the
   change, interleaved on the same machine. Compare per-flush latency at
   each size.
2. **Live:** one Release session on the change against a same-day Release
   control build, identified by each transcript's `build:` line. Compare
   `render: … arrival→paint` and the `main-output.storage-edit` and
   `main-output.eviction-trim` phases, bucketed near-kill vs elsewhere and
   normalised per kill.

**Expected: noise-level**, because the same work runs. If either
comparison shows more than noise, I stop and report before handing over.

**Behaviour check:** the window-bound macOS tests pass unchanged, and you
live-test:

- copy-with-colour in all three formats;
- a link click and its tooltip;
- the live-tail split while scrolled back;
- a long session past the scrollback cap.

**After you're happy:** an ordinary macOS release. The version bump and the
release steps happen then, not in this change.

## 7. Questions

- **Q1.** Builder approach A, the platform type aliases?
- **Q2.** Move the coalescing feed (snapshot, detached drain, frame ticker)
  into the core, as well as the inbox? Recommended: yes. It's the #42/#65
  lesson in code.
- **Q3.** Add `MudOutputCore` and its tests to the `MudCore-iOS` scheme in
  this change? Recommended: yes. It's what proves the target is
  platform-neutral.
- **Q4.** Leave the chat log's parallel builder and anchor code alone until
  I5? Recommended: yes.

## 8. Results (2026-12-09)

**Built as proposed**, with one addition the iOS gate forced: the bold and
italic traits are named per platform (`.bold` vs `.traitBold`), so the
builder exposes them to its tests.

**Offline A/B:** `DocumentSizeSoakBench`, Release (`-c release
-Xswiftc -enable-testing`). Ten interleaved pairs, control `7164c243`
against the change. Per-flush latency, median of the ten runs:

| Cap | Control P50 (range) | Change P50 (range) | Control P95 | Change P95 | Control MAX | Change MAX |
|---|---|---|---|---|---|---|
| 5,000 | 2.99 ms (2.81–3.13) | 2.98 ms (2.89–3.08) | 3.88 | 3.79 | 17.10 | 16.91 |
| 10,000 | 3.04 ms (2.94–3.14) | 3.03 ms (2.91–3.13) | 3.79 | 4.11 | 22.79 | 22.48 |
| 25,000 | 2.92 ms (2.75–3.09) | 2.96 ms (2.82–3.06) | 3.78 | 3.85 | 37.42 | 38.69 |
| 50,000 | 2.48 ms (2.31–2.84) | 2.46 ms (2.22–2.78) | 3.70 | 3.62 | 63.16 | 64.98 |

Noise-level. The P50 ranges overlap at every size, and no column moves the
same way at every cap. After the first five pairs, 25k read +0.15 ms; the
next five (run change-first) brought it to +0.04 ms.

**iOS gate:** `MudOutputCoreTests` (48 tests) pass on the iOS simulator.
Each iOS run also failed one `SessionController` timed test (a ~14 s wait),
a different one each run. The control checkout fails the same way, so
that's pre-existing simulator flakiness, not this change.

**Live A/B.** The control is the user's same-day morning session
(`session-20261209-080453`, build `aaf2e96a` dirty). Its render path is
identical to the change's base: nothing differs in `MudOutputView_macOS`,
the scrollback store or the app sources between the two commits. It's
compared with the change's session (`session-20261209-095517`). Kills are
"You receive N experience points". Near-kill means within 30 transcript lines
of one, and the first minute of each session is excluded. Only frames over
budget reach the transcript (flush > 12 ms or arrival→paint > 120 ms):

| Session | Kills | Doc max | Near-kill slow frames per kill | arrival→paint med / p90 | flush med / p90 |
|---|---|---|---|---|---|
| Control (morning) | 534 | 29,586 lines | 3.17 | 20 / 54 ms | 15 / 28 ms |
| Change | 141 | 1,999 lines | 3.17 | 18 / 51 ms | 16 / 27 ms |

Neither session had a `main-output.*` phase over 50 ms. Noise-level. The
caveat is that the scrollback limit differed: the control ran at 100,000
and the change at 1,000. The user chose not to run a 100k session for this.

**Eviction live.** At the 1,000-line limit the change session trimmed five
times (1,99x → 1,000 lines). Three trims came while scrolled back: one
`restored` (the anchor line survived) and two `clamped` (the anchor line
was itself evicted, so the view falls back to the oldest line). These are
the same rules as before, now in `RenderedLineIndex`.
