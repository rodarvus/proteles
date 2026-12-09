# iOS arc — phase review (I0b–I10)

> **Status: approved 2026-12-09, all five questions (D-131).** Q4: both
> `roomchars` and the one-time offer to send `eqdata`/`slist`. Q5: its own
> document beside `DESIGN.md`. A review of the phases in `IOS_PORT_PLAN.md`
> §4b (#94–#104): their relative size and complexity, their ordering, and
> whether each phase's text is correct against the decisions and the code.
> No time figures.

## 1. Summary

The phases are the right ones, but three are in the wrong place:

- **I6 can't reach its exit until S&D and the mapper run on iOS.** Those
  arrive in I7 and I8.
- **The `MudOutputCore` extraction belongs before I1, not in I3.** I1's
  first view needs exactly what the extraction moves.
- **The external TestFlight round sits in I10.** The plan wants it early
  so App Review looks at the Lua surface before I8 commits to an import
  design.

Separately, some session glue that iOS needs lives in the macOS app
target. #87 is moving to the I0b/I1 boundary, but with S&D arriving only
in I8 it needs a wider reach there than it had at I6. And I4/I5 have no
iOS design north-star to build against.

## 2. Relative size and complexity

What makes a phase hard here is the *kind* of difficulty, not its bulk.
The kinds:

- **engineering:** known work, verifiable by tests and replay;
- **device:** behaviour only a real device shows, which the recordings
  can't replay;
- **design:** UX that needs a proposal before code;
- **policy:** App Store review;
- **product:** a judgment only live play can make.

| Tier | Phase | Kind | Where the difficulty is |
|---|---|---|---|
| Small | I0b — app shell (#94) | engineering | A new target in `project.yml`, and `ProtelesPaths` behind its one override point (55 references, 35 files). The only outside dependency is your Apple account (certificates, the App Store Connect record) and a settled name (§6 Q4). |
| Small | #87 — first-use tags | design | Little code. The care is in the wording: what turns on, and that paging goes off. Scope grows with this review (§4, C2). |
| Small | I9 — audio (#103) | device | `AVAudioSession` citizenship. Most of it is moving `CuePlayerController` and `SpeechController` out of the macOS app target (O4). |
| Medium | I1 — connect & read (#95) | engineering + design | Mostly composition (`WorldsModel`, `NetworkConnection`, Keychain), once the extraction is done (O2). The design input is the view's element structure: the per-line accessibility tree (#105) and the announcement seam (#106) decide it. |
| Medium | I4 — input & touch (#98) | design + device | The input cluster is a full rewrite, but its engines are reused. Thumb ergonomics, the accessory row and the button pages are only judged on a phone. |
| Medium | I7 — mapper (#101) | engineering + decision | The Canvas and `MapLayout`/`Pathfinder` are portable. Needs a `CGImage` texture path and touch gestures. The iCloud/Files mechanism (§6 Q1) is a decision this phase makes, and I8 inherits it. |
| Medium | I10 — release (#104) | policy | Little code. The unknown is review of the Lua surface (2.5.2/4.7). O3 moves most of that unknown earlier. |
| Large | I2 — lifecycle (#96) | device | The defining iOS constraint: no background socket. The parts exist (resume, refill, autologin), but suspension, reclaimed sockets and copyover-while-away are only seen on a device. |
| Large | I3 — output parity (#97) | engineering + device | The render hot path. On macOS the same view took 49 commits, 25 of them about scrolling, plus the #65 arc after it shipped. |
| Large | I5 — surface & layouts (#99) | design | Two layouts (iPhone stream-first, iPad resizable dock). `DESIGN.md` says iPad "gets its own approach" but doesn't give one (O5). |
| Large | I8 — scripting & transfer (#102) | policy + decision | Plugin import under 2.5.2/4.7, S&D distribution (§6 Q2), and replacing `Process()`, which iOS lacks (S&D installer, plugin downloader, exporter). The transfer bundle is engineering once I7 has decided the mechanism. |
| Large | I6 — lenses (#100) | product + design | The experiment the S-arc was built for. Its success is a judgment from live play. It also has the always-on classification A/B to run before a lens flips `wantsSemanticEvents` (arc review finding 5). |

## 3. Ordering

### O1. I6 needs S&D and the mapper, which arrive later

I6's exit: "the user can play a CP through lenses." The CP journey in
`LENS_DESIGN.md` §8:

- attack the next target: `targets.list` (`xcp <index>`), which comes from
  **S&D's publish**;
- the targeting keyword: S&D's stored keyword, plus `SnDdb.db`'s keyword
  exceptions;
- go to the target: **S&D's `go`** or the **Mapper**, with the player's
  map.

On iOS, S&D arrives in I8 (its installer uses `Process()`, and its
distribution is §6 Q2), and the player's map in I7. So before I7 and I8,
I6 can show the quest, but it can't act on a campaign.

**Recommendation:** order the tail **I7 → I8 → I6 → I9 → I10**. Lenses then
meet the player's real setup, which is also the setup the S-arc was
validated against.

*Rejected:* pulling only "S&D on iOS" ahead of I6. It drags I8's hardest
part (policy and distribution) forward without the transfer it depends on.

### O2. Extract `MudOutputCore` before I1

I1's view is "append-only, ANSI-styled, bounded". Styling is
`AttributedStringBuilder`, and bounding is `RenderCoordinator`'s eviction.
Both sit in `MudOutputView_macOS`, and moving them out is I3 step 1. Done
at I3, I1 builds a stopgap copy and I3 replaces it.

**Recommendation:** make the extraction its own step **before I0b**. It's
macOS-only work, so it can ship as an ordinary macOS release. It's the
render hot path, so it still needs its measurement plan against a same-day
Release control. I3 becomes "port the behaviours" alone.

### O3. Run the first external TestFlight right after I1

I10 says: "External TestFlight round (forces an early Beta App Review
look)". At I10 it isn't early. The Lua runtime and the bundled plugins
(dinv, leveldb, the native ports) live in MudCore and run from I1. So the
I1 build already carries the surface review will judge.

**Recommendation:** submit an external TestFlight build after I1. What
review says then shapes I8's import design, instead of testing it after
the fact. I10 keeps launch, screenshots and the privacy label.

### O4. Lift the session glue out of the macOS app target

These are things iOS needs, held in `apps/ProtelesApp_macOS`:

- the session wiring in `ContentView`;
- resume: `ProtelesApp+Resume`, `ContentView+Resume`;
- `NotificationController`;
- `CuePlayerController` and `SpeechController`, which import AppKit;
- the completion caches.

Left there, I1, I2 and I9 each re-create a piece of them.

**Recommendation:** an explicit step in I0b, moving them into MudUI (or
MudCore where AppKit-free), with no change in behaviour on macOS.

### O5. I4 and I5 need an iOS design north-star

`DESIGN.md` is the macOS UX north-star, and it defers iPad to "its own
approach". I4 and I5 are the phases most shaped by design.

**Recommendation:** a short iOS section of `DESIGN.md` (or a sibling
document) before I4. It would cover thumb reach, the stream-first iPhone
shape, the dock on iPad, and what's one gesture away. Draw on BlowTorch's
and MUDRammer's touch lessons (§1.2).

## 4. Correctness

- **C1. #87's issue text contradicts D-130.** It still reads "Owner:
  whichever phase ships the first lens (I6)". It needs a comment pointing
  at D-130 (1) and its new place.
- **C2. On iOS before I8, #87 is the only thing that switches tags on.**
  - **Occupants:** on macOS, S&D turns `tags roomchars on`. On iOS before
    I8 nothing does, so Consider and attack-by-keyword are absent. #87's
    families should include `roomchars`.
  - **Worn items and spells:** nothing in Proteles' own code sends `eqdata`
    or `slist`. Only `invdata` is sent (by Inventory Serials), and dinv
    sends `eqdata` when it's loaded. Worn items are "complete only after an
    `eqdata`" (`STATE_MODEL.md`), and spells need an `slist`. So on a fresh
    install, worn items and spells stay absent until the player types
    those commands.
  - **Question for you:** D-123 has S0b listen only. Should #87's first-use
    flow also offer to solicit these once (`eqdata`, `slist`), or is that
    lens behaviour for I6?
- **C3. I9's sound is silent until then.** Cues play through a controller
  in the macOS app target, so I1–I8 have no sound on iOS unless O4 moves
  it. That's fine if it's known, and O4 makes it moot.
- **C4. I8's text "S&D per the ⚖︎ decision"** points at §6 Q2, which is
  still open. Under O1 it now gates I6 too, so it wants an answer before
  I8 starts.
- **C5. The rest checks out:**
  - I1's transport is plain telnet (D-130 (3)).
  - #105 and #106 precede the first view (D-120, D-122).
  - I2's resume reuses the one-batch refill.
  - I7 decides the mechanism I8 reuses.
  - I9's deferred accessibility list matches §1.6.

## 5. The sequence this proposes

1. **Extract `MudOutputCore`.** A macOS release, measured (O2).
2. **I0b.** App shell plus lifting the session glue (O4); the name settled.
3. **#87.** First-use tags, now including `roomchars` and C2's answer.
4. **I1.** Connect and read, on `MudOutputCore`, with #105 and #106
   designed first.
5. **External TestFlight round** (O3).
6. **I2.** Lifecycle.
7. **I3.** Port the output behaviours.
8. **iOS design north-star** (O5).
9. **I4.** Input and touch.
10. **I5.** Surface and layouts.
11. **I7.** Mapper and the DB import mechanism.
12. **I8.** Scripting, S&D and transfer; §6 Q2 answered first.
13. **I6.** Lenses, on the player's full setup.
14. **I9.** Audio.
15. **I10.** Launch.

What does not change: the phases' scope, apart from I3 losing step 1 and
I10 losing the external round; D-120's and D-122's constraints; macOS 1.0
running in parallel; and the S-arc's place ahead of I6.

## 6. Questions

- **Q1.** Reorder the tail to I7 → I8 → I6 (O1)?
- **Q2.** Move the `MudOutputCore` extraction ahead of I0b, as a macOS
  release (O2)?
- **Q3.** An external TestFlight round right after I1 (O3)?
- **Q4.** #87's reach on iOS (C2): add `roomchars`, and offer to solicit
  `eqdata`/`slist` once, or leave the soliciting to lenses?
- **Q5.** An iOS design north-star before I4 (O5): a section of `DESIGN.md`,
  or its own document?

If you agree, the changes become a D-NN entry, plan §4/§4b edits, and
comments on the affected issues (#87, #97, #100, #104).
