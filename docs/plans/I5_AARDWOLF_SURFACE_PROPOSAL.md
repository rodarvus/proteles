# I5 — Aardwolf surface & the two layouts: proposal

Status: **approved** 2026-12-14, all questions as recommended (§9, D-138). **Partly superseded** the same day by [`I5_PEEKS_PROPOSAL.md`](I5_PEEKS_PROPOSAL.md) (D-139): the iPad dock, the iPhone sheet and the HUD's place changed after the first sitting. Issue #99. Designed
against [`docs/DESIGN_IOS.md`](../DESIGN_IOS.md) (D-136) and the movement pad
and floating tray as built (D-137).

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b, verbatim:

> **I5 — Aardwolf surface & the two layouts** (#99).
> Six-bar HUD, chat panels, group panel, room info; the iPhone stream-first
> layout (swipeable/sheet panels) and the iPad panel-dock layout (continuously
> resizable panes, Stage-Manager-safe); layout persistence per world.
> *Exit:* daily-drivable on iPad; iPhone good for a commute session.

D-136 settled two of the shapes: iPhone panels are **sheets with detents**,
one at a time over the stream (so "swipeable" is not built), and the iPad dock
is **one trailing column** of stacked, collapsible panels with a resizable
width.

**My reading.** I5 puts the Aardwolf information the Mac shows around the
output onto iOS: vitals always visible, and channels, group and room one tap
away (iPhone) or always open beside the output (iPad). Layout is per world and
remembered. The output, the input and the tray stay exactly as I4 left them.

## 2. What I found

- **The views mostly exist and already compile for iOS.**
  - `GaugeBarView` (the Mac's six-bar HUD: health, mana, moves, TNL, enemy,
    alignment, plus the connection dot and tick timer).
  - `ChatView` (channels with a source filter). Its macOS log is AppKit, and
    it already has an iOS branch: a SwiftUI `LazyVStack` of attributed lines.
  - `GroupPanel` (members with vitals and quest; invite accept/decline sends
    commands).
  - `InfoPanel` (the Mac's Character block: stats, hitroll/damroll, gold, QP,
    level, foe).
- **The data is already shared.** `SessionLiveState.gmcp` feeds the HUD,
  group and character views; `AppSession.chat` feeds channels;
  `AppSession.actionableState` (S0b) holds the room, its exits, who's here and
  what's on the floor. #87 turned on the tag families these need on iOS.
- **There is no "room info" panel on the Mac.** The room shows in the map
  panel's header and in the debug State Inspector (`StateInspectorView+Room`).
  The iOS room panel is new, built on S0b's state (§9 Q1).
- **The Mac's layout is global**, kept in `UserDefaults` by `LayoutStore`
  as a tiling tree with floating and detached panels. None of that shape fits
  iOS, and it isn't per world.
- **The session screen today:** the navigation bar (world name, connection
  state, ✕ and ⋯), the output with the floating tray over its bottom-right
  corner, and the input bar. No HUD and no panels.

## 3. What changes

### A. The layout model (MudCore, pure, tested)
- A value type, `SessionLayout`: whether the iPad dock is shown, its width,
  the panels in it in order and which are collapsed, and the last panel opened
  as an iPhone sheet. `Codable`, tolerant of unknown panels, clamped to sane
  widths.
- Saved per world, keyed by the world's id (as I4 keys the starter page).
  Read when a session opens, written when it changes.

### B. The HUD
- **iPad (regular width):** the Mac's `GaugeBarView` as a full row under the
  navigation bar, with the default bar set.
- **iPhone (compact width):** a thin strip of the same six bars under the
  navigation bar, without the text overlay (§9 Q4). Tapping it shows the
  numbers in a small popover.
- Both read `SessionLiveState.gmcp`, so a vitals packet re-renders only the
  HUD (the Mac's #61 arrangement).

### C. The panels
- **Channels:** the existing `ChatView`, iOS branch, with its source filter.
  The list is capped to the newest lines that the model keeps; nothing new is
  stored.
- **Group:** the existing `GroupPanel`, with `onCommand` sending through the
  session, so accepting an invite works.
- **Room:** a new view over S0b: the room's name and area, its exits (closed
  doors marked, as the pad does), who's here and what's on the floor. Read
  only in I5 (§9 Q1).
- **Character:** the existing `InfoPanel`, if §9 Q2 says so.

### D. The iPhone shape
- A **panels button** at the leading edge of the input bar (DESIGN_IOS §4).
  It opens a sheet listing the panels; picking one shows it in the sheet at
  the medium detent, so the newest output stays visible above it. Large detent
  for reading a long channel history. Swipe down closes it.
- The floating tray stays where it is. The HUD sits at the top, away from it.

### E. The iPad dock
- At a **regular horizontal size class** the screen splits: the output column
  (HUD, output, floating tray, input bar) on the leading side, the dock on the
  trailing side.
- The **divider drags continuously**; the dock's width persists. A toolbar
  button shows and hides the dock.
- Panels **stack** in the dock, each with a title bar that collapses it to the
  title. Expanded panels share the column's height (§9 Q3). A panel's menu
  moves it up or down.
- **Stage Manager, Split View, Slide Over:** the switch is the window's size
  class, not the device. Narrow the window and the iPad shows the iPhone shape
  with sheets; widen it and the dock comes back with the same panels.

### F. Docs and checks
- `DESIGN_IOS.md` §4 and §5 still draw the tray as a band across the screen.
  Both diagrams are redrawn to show the floating tray, the HUD and the panels
  button, and §5's "the tray stays visible above the input" is reworded.
- Each new surface (HUD, sheet, dock, room panel) joins the accessibility
  audit the day it lands.

## 4. What does not change

- The Mac: its layout, panels, HUD and `LayoutStore`. The shared views
  change only where iOS needs a parameter, and the Mac keeps its behaviour.
- The output view, the command input, the tray and the pad (I3, I4).
- The panel models (`ChatModel`, `GMCPStateModel`, S0b's state).
- No map (I7), no lenses (I6), no Search-and-Destroy or Consider panel (I8).
- No free arrangement on iOS: one dock column, no floating panels, one
  session window (DESIGN_IOS §5).

## 5. Options considered

- **Port the Mac's tiling `LayoutStore` to iOS** — rejected: it carries
  floating and detached panels and free splits, which DESIGN_IOS rules out, and
  it is global, not per world.
- **A UIKit TextKit chat log on iOS, like the Mac's AppKit one** — not now.
  The Mac moved to AppKit for channel histories in the thousands of lines. A
  glance panel on iOS starts with the existing SwiftUI branch, capped and
  measured (§7). If it janks, the UIKit log becomes its own issue.
- **`NavigationSplitView` for the iPad dock** — rejected: its column is a
  sidebar with system-managed widths, not a continuously resizable trailing
  pane, and it collapses on its own rules rather than ours.
- **Full-screen panels swiped between on iPhone** — rejected by D-136 (it
  puts horizontal swipes near the stream).

## 6. Impact

- **Vitals re-render the HUD per GMCP packet.** That's a per-packet path, so
  it gets the measurement in §7.
- **The dock narrows the output.** The output rewraps when the dock opens or
  its width changes, including continuously while dragging the divider. I3's
  anchoring keeps the reading position, but a long scrollback rewrapping on
  every drag step is the likeliest source of a slow frame. If it is, the width
  applies at the end of the drag, with the output dimmed during it.
- **The floating tray** stays over the output column's corner, never over the
  dock.
- **Persistence:** new per-world keys; nothing existing is migrated.
- **What could regress:** I3's scroll anchoring under width changes; the
  keyboard rule (the tray hides with the on-screen keyboard); the audit, which
  gains surfaces.

## 7. Verification

**Measurement plan (agreed before building, per CLAUDE.md):**
- A/B on the iPad against a same-day Release control (`e9880546`), as for I3:
  about ten minutes of fighting each, the transcript's `build:` line
  identifying each.
- Compared per kill: slow frames (the frame-stats notes) and `UI stall` notes,
  near-kill against elsewhere.
- Pass: no more slow frames or stalls per kill with the HUD and dock open
  than the control.
- Separately, a Time Profiler trace while dragging the dock divider over a long
  scrollback.

**Also:**
- `SessionLayout` unit tests: round-trip, unknown panels dropped, width
  clamping, per-world keys.
- Simulator: iPhone (sheet, detents, HUD), iPad (dock open/closed, resize,
  collapse, reorder), and an iPad window narrowed to compact width and back.
  The fake MUD sends group, channel and room data for this.
- Accessibility audit on each new surface.
- The user's sittings: a session on the iPad as a daily driver, and the
  iPhone shape in the Simulator (no iPhone device; the external TestFlight
  round covers real thumbs).

## 8. Order of work

1. A — `SessionLayout` and its tests.
2. B — the HUD on both shapes.
3. C — the room panel (and Character, per Q2).
4. D — the iPhone sheet and panels button.
5. E — the iPad dock, resizing and persistence.
6. F — the DESIGN_IOS diagrams; the A/B and the profile.

Built and installed on the iPad in stages, committed once the user has played
it, as in I4.

## 9. Questions (answered 2026-12-14: all as recommended)

1. **The room panel:** read only in I5 (name, area, exits, who's here, floor
   items), with acting on them left to I6's lenses *(recommended: lenses are
   where acting on room state is being designed, LENS_DESIGN.md)*? Or tap an
   exit to move and an occupant to `consider` now?
2. **The Character panel:** include the Mac's existing Character block as a
   fourth panel *(recommended: it already compiles for iOS, and on the Mac it
   floats by default, so a daily-driver iPad will miss it)*? Or keep to the
   plan's three panels?
3. **Panel heights in the dock:** expanded panels share the column equally,
   and collapsing one gives its space to the others *(recommended: no dividers
   to fiddle with, D-122)*? Or draggable dividers between panels?
4. **The iPhone HUD:** thin bars with no numbers, and a tap shows them
   *(recommended: glanceable, and Aardwolf's prompt already carries the numbers
   in the output)*? Or bars with the numbers always drawn on them, as on the
   iPad?
