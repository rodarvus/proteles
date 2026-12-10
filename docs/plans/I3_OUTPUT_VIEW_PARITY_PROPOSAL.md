# I3 — Output view parity: proposal

Status: **approved** 2026-12-10, all five questions as recommended (§9).
Issue #97.

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b (v0.9), verbatim:

> **I3 — Output view parity** (#97). Port the behaviours over
> `MudOutputCore` (extracted before I0b, D-131): render
> coalescing, eviction-bounded storage, scroll anchoring, selection +
> copy-with-color, tappable links, pinch/manual font sizing.
> *Exit:* a combat burst scrolls smoothly on the user's actual phone;
> scrollback is trustworthy.

**My reading.** I1's output view is append-only and follows the bottom. I3
makes it the view you read the game in: scroll back without losing your
place, select and copy (with colours if you want them), tap links, and size
the text with your fingers. "Smoothly" is a performance claim, so it gets a
measured A/B on a real device (§6), and "trustworthy" means scrolling back
never jumps, loses lines or shows the wrong lines.

**A conflict to settle first (Q1).** The exit says "the user's actual
phone", but D-117 records that there is no physical iPhone: on-device
performance is verified on the iPad, and iPhone hardware arrives with
external TestFlight testers. I read the exit as "on the iPad", and would
amend the plan's text to say so.

## 2. What I found

- **Already done in I1:** render coalescing (`OutputFeed`, one flush per
  16 ms frame) and eviction-bounded storage (`RenderedDocument`, batched
  trims). Both shared with macOS and measured there. I3 keeps them.
- **The I1 gap:** while you're scrolled up, an eviction trim (every 1,000
  evicted lines, i.e. after the scrollback cap fills) deletes from the top
  of the text, and the text under you jumps. macOS solves it by capturing a
  line-based anchor before the trim and restoring it after
  (`RenderedLineIndex`, already in MudOutputCore); iOS needs only the
  geometry half: which character is at the top of the view, and where a
  character is now.
- **Following the bottom with TextKit 2:** macOS needed a bounded "tail
  reconciler" because TextKit 2's estimated heights made scroll-to-end land
  short during bursts (#65). The I1 view uses `scrollRangeToVisible`, which
  lays out the tail; it looked right in I1 testing, but I have no burst
  evidence on the iPad yet. The A/B (§6) will show it.
- **Links already reach the view:** URLs, Rich Exits (off by default),
  plugin hyperlinks, mapper results and the soundpack's command lists all
  render as `proteles-cmd:` or web links. On iOS they're inert, because the
  view isn't selectable.
- **Copy with colour:** the three encoders (ANSI, Aardwolf `@` codes, HTML)
  are in MudOutputCore; macOS exposes them as context-menu items.
- **Telemetry:** macOS writes slow frames (`render:`), main-thread stalls
  and perf summaries into the transcript, in its "full attribution"
  diagnostics mode. None of it runs on iOS, so there's no baseline to
  measure I3 against yet.

## 3. What changes

### A. Telemetry first (its own commit; it becomes the control build)

- Move the platform-neutral diagnostics loops out of the macOS
  `ContentView+Diagnostics` into MudAppCore: the main-thread stall
  watchdog, the slow-frame note and the perf-summary drain. Pure code
  motion for macOS (same notes, same thresholds, same modes). The
  macOS-only text-view health snapshots stay in the macOS app.
- The iOS app runs them, with the session's render stats from
  `OutputRenderer.onFrameFlush`, in "full attribution" mode for these
  development builds (there's no settings screen yet).
- This build, installed on the iPad, is the **control** for §6.

### B. Scroll anchoring

- Before a flush that will trim, while scrolled up: capture the anchor (the
  line at the top of the view, the character within it, and the offset
  from that line's top) with TextKit 2 geometry. After the trim: put the
  same character back at the same place. Same algorithm as macOS, over
  `RenderedLineIndex`.
- Appends below don't move what you're reading; that's checked with a test
  rather than assumed.
- Following the bottom stays as in I1 (the reader's own scrolling switches
  it off and on). If the A/B shows the tail landing short during bursts,
  I port the macOS reconciler's bounded re-check; if not, it stays out.

### C. Selection and copy

- The view becomes selectable (long-press, drag handles, the system edit
  menu). Plain Copy is the system's.
- The edit menu gains **Copy with Colour Codes** (ANSI), **Copy as Aardwolf
  Codes** and **Copy as HTML**, the macOS three, through the same encoders
  (Q4).
- While you hold a selection, new output doesn't yank the view to the
  bottom; a trim that would cut into the selection clears it rather than
  leaving it pointing at different text.

### D. Tappable links

- A tap on a `proteles-cmd:` link sends its command (the same decoding as
  macOS); a web link opens in Safari. Through UIKit's text-item actions, so
  a long-press on a link still shows its preview and copy options.
- VoiceOver: links inside a line stay reachable from that line's element
  (its link rotor), so the per-line tree (D-120) is kept.

### E. Font sizing

- **Pinch** on the output resizes the text: a live, cheap preview while
  pinching, then one re-render at the new size when the fingers lift,
  keeping the line you were reading in place.
- **Manual:** Smaller / Larger / Default in the session's ⋯ menu, for
  anyone who can't or won't pinch (Q3).
- The size is remembered per device class (iPhone vs iPad defaults of 11 /
  13 pt stay the starting point); bounds 8–24 pt.

## 4. What does not change

- **macOS behaviour:** only A touches it, as code motion.
- **Not in I3:** the live-tail split, find, themes and font family, the
  command history and key row (I4), panels and the HUD (I5), the
  phone-shaped world list (#109, #111). Help and Marketplace stay inline
  (#110).

## 5. Options considered

- **Telemetry: move to MudAppCore (recommended) vs copy into the iOS app.**
  A copy would drift from the macOS original, and the two platforms'
  transcripts must read the same for comparisons to mean anything. Moving is
  code motion with no behaviour change, verified by the macOS gates and the
  same notes appearing in a macOS recording.
- **Pinch: re-render on release (recommended) vs re-render continuously.**
  Re-laying out up to the scrollback cap on every pinch step would stutter;
  a scale preview then one re-render is what MUDRammer and terminal apps do.
- **Copy formats: all three (recommended) vs plain only.** Parity is the
  phase's name; the encoders already exist.

## 6. Measurement plan (the hot path)

The render flush runs per frame, so per CLAUDE.md this is agreed before
implementation:

- **Control:** the A build (telemetry only), Release, on the iPad, the same
  day. **Test:** the full I3 build, Release, same iPad.
- **Activity:** the same kind of play in both, at least 15 minutes each
  with fights (bursts are where regressions show), plus a stretch of
  reading scrolled up while output streams. Area and mobs as close as you
  can make them.
- **Read from the recordings** (I copy them off the iPad): `render:` notes'
  flush time and arrival→paint, bucketed near-kill vs elsewhere and
  **normalised per kill**, and `stall` notes.
- **Pass:** no regression near kills against the control (p50 and p95 flush
  and arrival→paint within noise), no new stalls over 80 ms attributable to
  the view, and while scrolled up the view stays put through a trim (the
  anchor note says "restored").

## 7. Verification and test script

- **Gates:** the four macOS gates; the iOS gate with new tests (anchor
  capture and restore across a trim, appends not moving a scrolled-up view,
  selection cleared by a trim that cuts it, link decoding to a command,
  font-size bounds and persistence); the accessibility audit.
- **I check in the Simulator:** selection, the copy menu, a link, pinch and
  the menu sizes.
- **Your script, on the iPad:**
  1. Control build: play 15+ minutes with fights; read scrolled up for a
     while as output streams.
  2. I3 build: the same play.
  3. Scroll up during a fight: the text you're reading doesn't move; scroll
     back down and it follows again.
  4. Select across a few lines, Copy with Colour Codes, paste somewhere:
     colours preserved. Plain Copy: plain text.
  5. Links: type `spset` and tap an event's settings link (it only shows
     that event's settings); `say https://www.aardwolf.com` and tap the URL
     in your own echo (opens Safari).
  6. Pinch the text larger and smaller; use the ⋯ menu sizes; relaunch:
     your size is kept.

## 8. Order of work

1. This proposal approved.
2. A (telemetry) as its own commit; Release on the iPad; you play the
   control session.
3. B–E with tests, one commit per piece after your OK.
4. Test build on the iPad; you play the test session; I compare and report.
5. Close #97.

## 9. Questions (answered 2026-12-10: all as recommended)

1. **The exit device:** verify on the iPad (D-117) and amend the plan text
   from "the user's actual phone"? (recommended)
2. **The measurement plan (§6):** approve it as written, including "full
   attribution" diagnostics on in both iOS builds?
3. **Font sizing:** pinch plus Smaller / Larger / Default in the ⋯ menu
   (recommended), or pinch only?
4. **Copy formats:** all three macOS formats in the edit menu
   (recommended), or plain Copy only for now?
5. **Telemetry:** move the diagnostics loops into MudAppCore (recommended),
   or copy them into the iOS app?

**Answers:** 1. the exit is verified on the iPad; the plan's text is amended
(v0.10). 2. the measurement plan as written, full attribution on in both
iOS builds. 3. pinch plus Smaller / Larger / Default in the ⋯ menu. 4. all
three copy formats. 5. the diagnostics loops move into MudAppCore.
