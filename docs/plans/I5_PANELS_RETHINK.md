# I5 — panels and lenses on touch: a rethink, for discussion

Status: **discussion settled** 2026-12-14 (§7's questions answered: all as recommended). The design goes forward as `I5_PEEKS_PROPOSAL.md`. It replaces
the iPad dock of D-138 (5) if we agree on a direction; the rest of I5 (the
panels' content, the per-world layout, the room panel) carries over.

## 1. Why the dock is wrong

From the user's first sitting with I5 on the iPad (screenshot, 2026-12-14):

- **It pushes the thumb controls inward.** The dock takes about a fifth of
  the width, so the pad and buttons sit at the output column's edge, well
  inside where a right thumb rests. Keeping the dock and keeping the controls
  at the edge are mutually exclusive.
- **It mostly duplicates the stream.** The Channels panel showed the same
  clan chat the output was showing.
- **Fixed equal heights fit no panel:** the room panel was cut off at its
  exits while Group had empty space.
- **The vitals sit at the top,** far from the newest line, the input and the
  thumbs. DESIGN_IOS §3.2 ("the top carries what you read: status") put them
  there; the Mac puts them above the input.

## 2. What the research found

**MUD clients:**
- **Mudlet's phone layout** (merged 1 Dec 2026, [PR #13023](https://github.com/Mudlet/Mudlet/pull/13023)):
  on a compact window there is no dock. One button per chat tab sits along the
  bottom; tapping it opens that tab over the game text, tapping again closes
  it, and each button carries an unread count. Larger windows keep the dock.
  This is the closest precedent to the "translucent buttons that open a
  panel" idea, from the largest open-source MUD client.
- **MUDRammer** (iOS, 2013–2015) had no panels at all. Its two translucent
  gesture controls sit just above the input, can be assigned to either side,
  and rest at 20% opacity. Its release notes record what failed: a pan
  gesture to open a drawer "was easy to do accidentally" (1.6.4), and status
  moved onto an always-visible button, "no need to open the sidebar" (1.7.2).
- **BlowTorch** (Android) overlays its buttons as a full-screen transparent
  layer whose misses pass through to the output. Its vitals bars, three thin
  bars at the bottom, exist only as dead code.
- **Mud Portal** (iOS, current) puts the D-pad on either side and has a "Keep
  Text Above Controls" option so the pad never covers the newest line.

**Apple:**
- A **non-modal sheet** is Apple's own "panel over live content" pattern
  ([HIG Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)).
  In iOS 26 a partial sheet is inset Liquid Glass and can
  [morph out of the button](https://developer.apple.com/videos/play/wwdc2025/323/)
  that opens it.
- **Popovers** are for small amounts of information, one at a time, and close
  when you tap outside ([HIG Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers)).
  They block touches elsewhere unless specific views pass through.
- **Glass** is for the control layer, not content. Text-heavy surfaces use the
  "regular" variant ([HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials)).
- Dismiss with an explicit action, not a timer ([HIG Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)).
- **Game controls:** frequent controls near the thumbs, at least 44 pt;
  secondary items at the top; "players expect to control movement using the
  left side of their screen" ([HIG Game controls](https://developer.apple.com/design/human-interface-guidelines/game-controls)).

**Games:**
- **Old School RuneScape Mobile** reworked its UI twice. Panels sit behind
  buttons on the right edge, one open at a time, with a collapse for the
  less-used ones ([rework](https://oldschool.runescape.wiki/w/Update:Mobile_UI_Rework_-_Overview_%26_Open_Beta)).
  The old popout "entirely obscures the Minimap, Orbs and Inventory"; it moved
  to a corner with three states: hidden, compact, full ([2.0](https://oldschool.runescape.wiki/w/Update:Mobile_UI_Rework_2.0_-_Overview_%26_Beta)).
  Players pushed back on "all tabs on the right".
- **Diablo Immortal's** always-on chat strip is a standing complaint because
  it can't be hidden.
- Panel animations over about 150 ms felt sluggish in combat; about 100 ms
  worked (one studio's report, low authority).

**Ergonomics** ([Hoober](https://www.uxmatters.com/mt/archives/2017/03/design-for-fingers-touch-and-people-part-1.php),
[Clark](https://alistapart.com/article/how-we-hold-our-gadgets/)):
- Phones: mostly thumbs, often two hands; people look at and touch the
  centre; corners need bigger targets.
- Tablets: 88% of use is seated, and large tablets are set down in about two
  of three sessions. Held in two hands, they're gripped halfway up the sides:
  **the bottom edge is the hardest zone**. On a stand or with a keyboard, the
  bottom is fine.
- No study settles where vitals should sit relative to the input. Bars read
  better than numbers at the edge of vision.

## 3. A mental model: peek

Panels and lenses become **peeks**: information you bring in, read or act
on, and put away, while the stream, the pad and the input stay live.

- **A peek is summoned from a button** that always shows its status: an
  unread count on Channels, an attention dot on Group when someone's hurt.
  The glance often needs no peek at all (MUDRammer 1.7.2's lesson).
- **It opens as one translucent card**, growing out of its button
  (~100 ms), over the older part of the stream, never over the newest line,
  the pad or the input.
- **It is non-modal:** taps outside it still reach the game. It stays until
  you put it away: tap its button again, swipe it off, or open another. No
  timers.
- **One at a time.** Opening another replaces it.
- **Two sizes,** compact and tall (OSRS's lesson), by dragging its edge.
- **Lenses are peeks too.** A target lens is a card of mobs you tap to
  attack, and it stays up while you fight. The same model serves I6.

## 4. Where the buttons go: the options

See the sketch in the conversation (three iPad frames).

- **A — A rail on the left edge,** vertical, at mid-height; cards open beside
  it over the upper-left of the stream.
  - For: the opposite hand from the pad (left thumb for information, right
    for action); on a held iPad, mid-height at the side is the easiest zone;
    the bottom stays free for the vitals and input.
  - Against: a new column of controls on the left, though narrow (about
    44 pt) and translucent.
- **B — A row along the bottom-left, above the input** (Mudlet's phone
  layout); cards rise from it.
  - For: a precedent players of the largest client will know; on a phone, the
    thumb zone.
  - Against: on a held iPad the bottom is the hardest zone; it shares the
    bottom with the vitals strip and the input.
- **C — One panels button and Apple's non-modal glass sheet,** inset at the
  bottom-left, panels switched inside it.
  - For: the platform's own component, with detents and dismissal for free.
  - Against: one more tap to reach a panel, no per-panel status on the
    buttons, and a sheet is bottom-anchored, where the thumbs and newest text
    are.

**Rejected:** the docked column (§1); OSRS's right-edge panels (players
pushed back, and our right edge is the pad's); full-screen panels (the game
can't pause).

## 5. The vitals

Move the HUD to **just above the input**, as on the Mac.
- The newest line and the input are where the eye already is; bars there sit
  in peripheral vision while reading.
- It matches the Mac, and MUDRammer anchored its controls there too. Against
  it: Mudlet's new phone layout puts its bars along the top (PR #13023,
  verified), and Old School RuneScape keeps its vital orbs top-right. Nobody
  has studied it; it's a judgement call.
- iPad: the full six-bar row with labels. iPhone: thin bars (the tap-target
  question from the first I5 build goes away if the bars aren't a button).

## 6. Related, smaller questions

- **Handedness.** MUDRammer, Mud Portal and Procreate all let the controls
  sit on either side, and Apple's game guidance expects movement on the left.
  A single "controls on the left" switch would mirror the pad and the rail.
- **The bottom-right cluster on a held iPad** is in the hardest zone. With a
  hardware keyboard or a stand it's fine; held, it might belong higher. Live
  play should tell us.
- **The pills over the newest text** (visible in the screenshot): Mud
  Portal's "keep text above controls" is one answer; a later question.

## 7. Movable controls (the user's direction, 2026-12-14)

> "Allow controls to sit on the left; ideally, we let players move them
> around, then we record relative position. I also think the default should
> _not_ be near the bottom. Either at the top-right or top-left, but very
> importantly, they can tweak to whatever works best for them ergonomically."

Proposed shape (see the second sketch in the conversation):

- **Clusters move, buttons don't.** The units are the action cluster (the
  button column with the pad beneath it) and the peek rail. Inside a
  cluster, the order is fixed. This keeps the reason DESIGN_IOS rules out
  free placement (BlowTorch's per-button grid editor, D-122) while giving the
  player the ergonomics. DESIGN_IOS §7.1 and §9 would be amended to say so.
- **Moved in an arrange mode,** from the ⋯ menu, not by long-pressing in
  play: the pad's drag-off and the buttons' long-press are taken, and
  MUDRammer's accidental-pan lesson applies. Each cluster shows a handle;
  dragging snaps to the edges, the corners and the centre lines; Done saves;
  Reset restores the default.
- **Relative position:** each cluster is stored as its nearest corner plus an
  offset in fractions of the output area's width and height, clamped so the
  cluster stays whole on screen and clear of the navigation bar, the vitals
  and the input. Corner-anchoring keeps "top-right" top-right through
  rotation and Stage Manager resizes.
- **Saved per device, not per world.** Ergonomics are the player's hands and
  device, not the game world (the iPhone and the iPad keep their own).
- **Default:** the action cluster top-right, the peek rail top-left, the
  vitals above the input. With the controls at the top, the newest output
  is never covered.

Questions (answered 2026-12-14; 2, 4 and 5 as recommended):
1. **The iPhone default.** *Answered 2026-12-14:* the phone defaults to the
   bottom-right (one-handed, the top is out of thumb reach), the iPad to the
   top. Both are movable.
2. **The software keyboard.** Today the tray hides while the keyboard is
   up. *Recommended:* a group hides only when the keyboard would cover it, so
   controls at the top stay usable while typing, and the phone's bottom
   default hides as today.
3. **The peek cards' anchor:** a card opens beside the peek rail, wherever
   the player put it, growing toward the screen's centre.
4. **Granularity:** two clusters (the action cluster and the rail), or the
   pad and the buttons separately too (three)? *Recommended:* two. The
   buttons belong with the pad (D-137), and fewer handles means less to
   arrange (D-122).
5. **The vitals just above the input** (§5). *Recommended:* yes, as on the
   Mac.

## 8. What carries over from the I5 build

The per-world layout model (its dock fields become the open peek and its
size), the room panel, the HUD view, the four panels' content, and the
audit's coverage. The dock, its divider and the iPad-only toolbar button go.
