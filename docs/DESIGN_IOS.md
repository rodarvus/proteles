# Proteles on iPhone and iPad — design north-star

> **Status: approved in principle (#109, D-136, 2026-12-14).** Nothing here
> is built yet. I4 (#98) and I5 (#99) are designed against this document, and
> it is validated live as they build: where play shows a call is wrong, the
> call changes here. The calls that were contested are marked **⚖︎**; §10
> records how each was settled.

This is the **why** behind the iOS UI, as [DESIGN.md](DESIGN.md) is for the
Mac. That document's principle 5 keeps it Mac-pure: "If/when Proteles reaches
iPad it gets its own approach." This is that approach (D-131 (5)). Where this
document says nothing, DESIGN.md's reasoning applies, adapted to touch. Where
the two disagree on iOS, this one wins.

---

## 1. Who we're designing for

The **same Aardwolf player, away from the desk**:

- **On iPhone:** a session on the commute or the sofa. One hand often holds the
  phone while the thumb plays. Sessions are short, and the keyboard covers
  half the screen whenever it's up.
- **On iPad:** a daily driver. On the sofa it's held in two hands. At a desk
  it often has a hardware keyboard, and then it should play like the Mac.

The product principle, in the user's words (D-122): **"an Aardwolf-first
experience that's sensible, rich, and straightforward, on mobile devices"** —
not endless customisation. V1 is wholesale. The player gets opinionated,
first-party defaults, not a layout editor or a rule builder.

We are **not** designing for authoring on glass. Nobody writes triggers on a
phone (port plan §1.2, lesson 3). The player's scripts, plugins and map come
from the Mac (I7, I8). What a phone player does adjust is small and
direct: text size, which panel is open, a button's command.

---

## 2. What carries over from DESIGN.md unchanged

- **§3.1 The output is sacred.** Never jank, never lose text, the MUD owns its
  colour, readable by default. I3 measured this on the iPad (#97).
- **§3.3 Glanceable, not noisy.** Status in shape and colour, motion only for
  real change, calm when idle.
- **§3.7 Trust & calm.** Local-first, forgiving, honest feedback. On iOS this
  includes design-for-disconnect (I2): a drop is the normal case, said plainly.
- **§5.1 Theme fidelity.** The MUSHclient default theme, matched from the
  references.
- **§7 Anti-patterns**, all of them.

What changes is §1 (who), §3.2 (keyboard-first), §3.4 (windows and panels)
and §3.6 (native). Each is replaced below.

---

## 3. Principles

Ranked. When two conflict, the higher one wins.

### 3.1 The stream and the input are never more than one gesture away
The raw game output is the home screen of a session, not one view among
several. Panels, sheets and (later) lenses sit **over** the stream or beside
it, never instead of it. Dismissing any of them is one swipe, and the stream
behind is exactly where you left it (I3's anchoring). The command input is
always on screen in a session. See §6 for the full list of what's one gesture
away.

### 3.2 Thumbs first on iPhone; the keyboard first when there is one
- **The thumb zone holds the play.** The bottom of the screen carries
  everything used in a fight: the input, the button page, movement. The top
  carries what you read: status, the world name, the menu. Nothing a fight
  needs lives in a top corner.
- **Touch targets are at least 44 pt**, including history and send controls.
  (BlowTorch's 20 dp history buttons are the anti-pattern.)
- **With a hardware keyboard** (iPad at a desk), DESIGN.md §3.2 applies in
  full: the input keeps focus, ↑/↓ recall history, Tab completes, and standard
  chords keep their standard meanings. We don't repurpose ⌘-arrows for
  movement the way MUDRammer did, because in a text field they're cursor keys.
  iPadOS's menu bar lists every command with its shortcut, as the Mac's does.
- **Follow the system's own signals.** Whether the software keyboard is up,
  and whether a hardware keyboard is attached, is read from the system, not
  a setting. (MUDRammer added keyboard auto-detection, reverted it, and kept a
  manual setting; ours comes from the keyboard's actual frame.)

### 3.3 Gestures you can't trigger by accident
The output takes the gestures every iOS text view has: vertical scroll, tap a
link, long-press to select, pinch to size (all shipped in I3). **Nothing
else.** No swipe-to-move, no swipe-for-history and no double-tap on the
output. MUDRammer removed its pan-to-open gesture because it "was easy to do
accidentally", and replaced double-tap. A misfired gesture in combat sends a
command the player didn't mean. Screen edges belong to the system.

Gestures that do act live on controls built for them. A swipe on the button
tray turns the page. A drag on a button sends its second command (⚖︎ Q3).

### 3.4 Opinionated defaults over configuration
Each surface ships finished for Aardwolf:
- a starter button page,
- a HUD showing the six bars,
- a fixed set of panels (channels, group, room, and later map and lenses),
- a dock that works without arranging.

Where the Mac offers arrangement (free splits, floating miniwindows,
anchoring), iOS offers one good shape per size and a few direct adjustments.
A new toggle has to justify itself against D-122.

### 3.5 Native iOS, not a port
- **Standard controls** throughout: SwiftUI and UIKit, Liquid Glass chrome,
  sheets with detents, menus, context menus, the system edit menu.
- **The chrome honours Dynamic Type**, Bold Text, Increase Contrast, Reduce
  Motion and Dark Mode. The output keeps its own monospaced size (I3's pinch
  and menu), because column art needs a fixed grid.
- **The keyboard resizes the output; it never pans the window.**
  (BlowTorch's `adjustPan` hid the newest output under the keyboard.) When the
  keyboard rises, the reading position holds: if you were at the bottom you
  stay at the bottom, and if you were reading back you stay on that line.
- **Haptics are light and mean something:** a tick when a button fires. They
  respect the system's settings.
- **Every orientation is supported**, and every size between them (Stage
  Manager, Split View, Slide Over).

### 3.6 Label as you build
Every control gets an accessibility label and hint when it is written, never
in a sweep later (D-120). The output keeps its per-line element tree (I1).
Each new screen joins the accessibility-audit UI test the day it lands. This
isn't a VoiceOver feature push (D-120 deferred those). It keeps the door open
cheaply.

---

## 4. The iPhone shape: stream first

Portrait, top to bottom:

```
┌──────────────────────────────┐
│ World · state            ⋯   │  nav bar: compact, always visible
│ ▬▬▬▬ ▬▬▬▬ ▬▬▬▬ ▬▬ ▬▬ ▬▬  ◆   │  HUD strip: six thin bars + enemy
│                              │
│  game output                 │  the stream, the rest of the screen
│  …                           │
│                        [⤓]   │  jump to newest, only while scrolled up
├──────────────────────────────┤
│ [N] [look] [score] [ … ]  ●○ │  button tray: one page, swipe for the next
├──────────────────────────────┤
│ [▣] command…           [↑]   │  input bar: panels, field, history
└──────────────────────────────┘
```

- **Keyboard up:** the tray steps aside and an **accessory row** rides on
  the keyboard: history ↑/↓, complete, stash (MUDRammer's swap-the-draft key),
  and a few common symbols. The output shrinks; the reading position holds.
  **Keyboard down:** swipe down on the output or tap outside the field; the
  tray comes back.
- **The nav bar stays.** MUDRammer hid its top bar on scroll and went back
  and forth on it; ours is thin, and it carries the connection state, which
  must always be visible.
- **Panels are sheets** (⚖︎ Q4). The panel button in the input bar opens a
  sheet listing the panels; the medium detent keeps the stream's newest lines
  visible above it, and the large detent is for reading a long channel
  history. One panel at a time; swipe down to close.
- **Landscape** keeps the same order. The tray drops to one row and the HUD
  strip shares the nav bar's line.
- **Send jumps to the newest line** (BlowTorch and MUDRammer both do this).
  You typed because you're acting now.

## 5. The iPad shape: the dock

At a regular horizontal size class:

```
┌──────────────────────────────────────────┬─────────────────┐
│ World · state                         ⋯  │ Group           │
│ ▬▬▬▬▬▬ ▬▬▬▬▬▬ ▬▬▬▬▬▬ ▬▬▬▬ ▬▬▬▬ ▬▬▬▬  ◆   │ …               │
│                                          ├─────────────────┤
│  game output                             │ Channels        │
│                                          │ …               │
│                                          ├─────────────────┤
│                                          │ Room            │
├──────────────────────────────────────────┤                 │
│ [N] [look] [score] [ … ]              ●○ │                 │
│ command…                              [↑]│                 │
└──────────────────────────────────────────┴─────────────────┘
                                           ↔ drag to resize
```

- **One dock column, on the trailing side** (⚖︎ Q5). Panels stack in it,
  each one collapsible to its title. The divider resizes continuously, and the
  column can close entirely.
- **The breakpoint is the window's width, not the device.** In a narrow
  Stage Manager window, Split View or Slide Over, the iPad shows the iPhone
  shape (§4) with sheets. Widen the window and the dock returns with the same
  panels open. The window never needs a "mode" switch.
- **The HUD is the full six-bar row**, as on the Mac. The button tray stays
  visible above the input even with a hardware keyboard, like the Mac's
  command bar docked at the bottom.
- **Layout persists per world:** the dock's width, which panels are open and
  their order (I5).
- **One session window in V1.** Multiple windows (two characters side by
  side) are a later possibility, not a V1 shape.

## 6. One gesture away

| You want | How | Always available? |
|---|---|---|
| The live stream | It's the screen; dismiss a sheet with one swipe | Yes |
| The newest line | Tap ⤓ (shown only while scrolled up), or send a command | Yes |
| To type | Tap the field (iPad keyboard: it already has focus) | Yes |
| Vitals and enemy | The HUD strip / row | Yes, never hidden |
| A command button | Tap it on the tray; swipe the tray for the next page | Yes, while the keyboard is down |
| History | ↑ on the input bar or accessory row; ↑ on a hardware keyboard | Yes |
| A panel | iPhone: the panel button, then the panel. iPad: it's in the dock | One tap (iPhone), zero (iPad) |
| Worlds, text size, diagnostics | The ⋯ menu | Yes |

## 7. Touch controls

### 7.1 Button pages
The Mac's button model (D-97: groups of buttons, momentary or toggle, tint,
icon, fired through `session.fire`) becomes **pages**. One group is one
page. The tray shows one page at a time, and a horizontal swipe on the tray
(never the output) turns it, with page dots for orientation.

- **A fixed grid, not free placement.** Buttons flow into the tray's width.
  BlowTorch's free placement needs a grid editor with rubber-band selection,
  snap settings and per-button pixel sizes. That's the customisation surface
  D-122 rules out.
- **A starter page ships for Aardwolf** for any world without buttons:
  movement first (⚖︎ Q2), then `look`, `score` and a few others drawn from
  BlowTorch's shipped default (a compass of N/E/S/W/U/D with `look` and
  `score`).
- **Editing on the device** is limited to add, change label and command,
  delete, and reorder, in a sheet reached by long-pressing a button
  (⚖︎ Q1). Tints, icons and new pages come from the Mac.
- **Buttons and scripts agree.** A button fires exactly as typing its command
  would, as on the Mac (DESIGN.md §3.5). Plugins drive buttons through the
  same scripting API (D-97).

### 7.2 Movement
Movement is the most frequent touch action, so it's on the first page and
reachable with one thumb. ⚖︎ Q2 picks its form. The two shipped precedents:
- BlowTorch's compass of ordinary buttons, where dragging off N sends
  `open north`;
- MUDRammer's radial pad, where you drag from its centre toward one of eight
  directions and release to send.

### 7.3 The keyboard
- The software keyboard is configured for commands (I1): no autocorrect,
  capitalisation, smart punctuation or predictions. Return sends and keeps the
  keyboard up.
- The accessory row (§4) holds history, complete, stash and symbols. Its
  contents are fixed in V1.
- Completion and the ghost hint reuse the Mac's engines (I4). They assist but
  never alter what's sent (DESIGN.md §4).

---

## 8. Panels and lenses

- **Panels are glance surfaces** (DESIGN.md §3.4's last principle holds):
  group, channels, room, and later the map (I7). Deep work, such as the
  Plugins and Worlds screens, happens in full sheets reached from the ⋯ menu.
- **Lenses (I6) live where panels live:** a sheet on iPhone, a dock panel on
  iPad, always views over the scrollback, with the stream one gesture away
  (LENS_DESIGN.md §1).

## 9. Anti-patterns (iOS additions)

On top of DESIGN.md §7:

- Gestures on the output that can fire by accident (swipe-to-move, edge pans
  on the stream).
- Panning the window for the keyboard instead of resizing the output.
- Controls under 44 pt.
- Anything a fight needs placed in a top corner.
- A manual "I have a hardware keyboard" setting.
- Free-placement layout editors on a phone.
- Hiding the connection state.

---

## 10. The contested calls (⚖︎), settled

Approved in principle with each recommendation (D-136), to be validated in
live play.


1. **Editing buttons on the device:** a minimal sheet (add, label and command,
   delete, reorder) reached by long-pressing a button *(recommended)*, or no
   on-device editing until Mac import arrives (I8)? Without it, an iPhone
   player has only the starter page until then.
2. **Movement:** a compass of ordinary buttons on the first page
   *(recommended: it's the D-97 model as it stands, and it's BlowTorch's
   shipped default)*, MUDRammer's radial drag pad, or both?
3. **Flip, a button's second command on drag-off:** add an optional second
   action to D-97's button model in I4 *(recommended: it gives the compass
   `open <dir>` without a second page, and is BlowTorch's signature)*, or
   leave the model as it is?
4. **iPhone panels:** sheets with detents, one at a time, over the stream
   *(recommended)*, or full-screen panels you swipe between (which would put
   horizontal swipes back near the stream)?
5. **The iPad dock:** one trailing column of stacked, collapsible panels with
   a resizable width *(recommended)*, or Mac-style free splits on any edge?

**A correction made with this document** (port plan v0.11): the plan's §1.2
credited BlowTorch with "long-press-anywhere buttons" and called it Aardwolf's
official Android client. Its source shows neither. A long-press on a button
opens its grid editor, a long-press on empty output starts text selection, and
its auto-create setting is stored but never read (`buttonwindow.lua`,
`buttonserver.lua`). Its repo has an Aardwolf-branded build target
(`BT_Aard`, last commit 2018), which isn't evidence of an official client.
