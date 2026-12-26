# Proteles on iPhone and iPad — design north-star

> **Status: approved in principle (#109, D-136, 2026-12-14).** I4 (#98) and
> I5 (#99) are designed against this document, and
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
several. Panels and (later) lenses open as peek cards **over** the stream,
never instead of it, and the game stays playable around them (D-139).
Dismissing one is one tap or swipe, and the stream
behind is exactly where you left it (I3's anchoring). The command input is
always on screen in a session. See §6 for the full list of what's one gesture
away.

### 3.2 Thumbs first on iPhone; the keyboard first when there is one
- **The controls go where the player's hands are, and the player decides
  where that is** (D-139). The buttons with the pad, and the peek rail, are
  two groups the player moves in an arrange mode; they're saved per device.
  The defaults follow how each device is held: on a phone, used one-handed,
  the bottom corners; on an iPad, held halfway up its sides or set on a
  stand, the top corners, which leaves the newest output uncovered.
  *Revised by D-139:* this bullet first put everything used in a fight at the
  bottom and status at the top.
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

Gestures that do act live on controls built for them. A swipe on the
buttons turns the page. A drag on a button sends its second command (⚖︎ Q3).

### 3.4 Opinionated defaults over configuration
Each surface ships finished for Aardwolf:
- a starter button page,
- a HUD showing the six bars,
- a fixed set of panels (channels, group, character, the map and the text
  map, and later lenses, the room among them), each a peek,
- controls placed well for the device by default, which the player can move
  (D-139).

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
- **Sounds are a guest** (D-149): they play alongside the player's music, and
  Silent Mode silences them. Notifications use iOS's own sound. Both are in
  ⋯ › Settings, off until turned on.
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

Portrait, top to bottom, with the default placements:

```
┌──────────────────────────────┐
│ World · state            ⋯   │  nav bar: compact, always visible
│                              │
│  game output                 │  the stream runs to the vitals
│  …                   [look]  │
│               ┌───────────┐  │  a peek card opens beside the rail,
│               │ Group    ✕ │  │  clear of the pad (D-139)
│               │ …          │  │
│  (◎)          └───────────┘  │
│  (◎)                 [N] [U] │  the buttons stack above the pad,
│  (◎)             [W] [◉] [E] │  bottom-right; the peek rail
│  (◎)             [D] [S]     │  bottom-left; both movable
│ ▬▬▬▬ ▬▬▬▬ ▬▬▬▬ ▬▬ ▬▬ ▬▬      │  vitals: thin bars, just above the input
├──────────────────────────────┤
│ command…               [↑]   │  input bar: field, history
└──────────────────────────────┘
```

- **Keyboard up:** a group anchored at the bottom steps aside (it would be
  under the keyboard), and an **accessory row** rides on the keyboard: history
  ↑/↓, complete, stash (MUDRammer's swap-the-draft key), and a few common
  symbols. The output shrinks; the reading position holds. **Keyboard down:**
  swipe down on the output or tap outside the field; the groups come back.
- **The nav bar stays.** MUDRammer hid its top bar on scroll and went back
  and forth on it; ours is thin, and it carries the connection state, which
  must always be visible.
- **Panels are peeks** (D-139, replacing D-136 (4)'s sheets). A rail of
  buttons, channels with its unread count, group and character, opens one
  panel at a time as a card beside the rail. The card is non-modal: the game
  stays playable around it. Group and character fit their content; channels,
  a running log, has a compact and a tall size. Its button or a swipe closes
  it, never a timer. On a phone it may cover some buttons, never the pad.
  Room information returns as a lens (#100): a plain room panel was tried
  and wasn't useful in play.
- **The map is two peeks** (D-140): the graphical map, wider than the other
  cards, and Aardwolf's own text map, sized to the drawing. On the graphical
  map a tap selects a room and a strip shows its name, exits and note, with
  **Go** to walk there; a long press opens the room's menu. A tap never
  walks: on glass a mistaken tap would send you across the world (§3.3).
- **Consider is a peek** (D-146): the room's mobs, a tap to attack. While the
  card is open the list keeps itself current.
- **Landscape** keeps the same shape; the groups keep their corners. The
  custom exits move beside the pad, and the rail scrolls.
- **Send jumps to the newest line** (BlowTorch and MUDRammer both do this).
  You typed because you're acting now.

### The way in (D-153)

- **An untouched install opens on a start screen:** Create a Character or Log
  In. Host and port stay under Connections. After that an iPhone opens on the
  list of worlds, with Connect on each row.
- **Questions with set answers get buttons** above the input, read from the
  game's own text. The iPhone's keyboard steps aside for them and comes back
  for a question that's typed. A question we can't read has no buttons.
- **The controls and vitals appear once the character is in the game,** and the
  keyboard goes down, so the first thing a new player can tap is the way north.
- **Nothing on arrival that a new player can't act on:** no plugin notices, no
  feeds offer. One question: whether to save the login they typed.

## 5. The iPad shape

At a regular horizontal size class, with the default placements:

```
┌────────────────────────────────────────────────────────┐
│ World · state                                       ⋯  │
│ (◎) ┌─────────────────┐                       [look]   │  rail top-left;
│ (◎) │ Channels   ⤢ ✕  │                       [score]  │  buttons and pad
│ (◎) │ …               │                          [ +]  │  top-right
│ (◎) │                 │                       [N] [U]  │
│     └─────────────────┘                   [W] [◉] [E]  │
│                                           [D] [S]      │
│  game output, full width; the newest lines uncovered   │
│ ▬▬▬▬▬▬ ▬▬▬▬▬▬ ▬▬▬▬▬▬ ▬▬▬▬ ▬▬▬▬ ▬▬▬▬                    │  vitals above
├────────────────────────────────────────────────────────┤  the input
│ command…                                            [↑]│
└────────────────────────────────────────────────────────┘
```

- **No dock** (D-139 withdraws D-136 (5)). In play a docked column pushed the
  pad and buttons in from the edge, mostly repeated the output, and fixed its
  panels' heights. The panels are peeks, as on the phone, and the output
  keeps its full width.
- **The vitals are the full six-bar row**, just above the input, as on the
  Mac.
- **Stage Manager, Split View, Slide Over:** a group keeps its corner as the
  window changes shape, and is clamped to stay whole on screen.
- **Where the controls sit is per device; the open peek and its size are per
  world** (D-139).
- **One session window in V1.** Multiple windows (two characters side by
  side) are a later possibility, not a V1 shape.

## 6. One gesture away

| You want | How | Always available? |
|---|---|---|
| The live stream | It's the screen; a peek card never blocks it | Yes |
| The newest line | Tap ⤓ (shown only while scrolled up), or send a command | Yes |
| To type | Tap the field (iPad keyboard: it already has focus) | Yes |
| Vitals and enemy | The vitals just above the input | Yes, never hidden |
| A command button | Tap it; swipe the buttons for the next page | Yes, unless the keyboard would cover it |
| History | ↑ on the input bar or accessory row; ↑ on a hardware keyboard | Yes |
| A panel | Its button on the peek rail; its badge shows news without opening | One tap |
| Worlds, text size | The ⋯ menu | Yes |
| Hide tag markers (on unless turned off), omit blank lines | ⋯ › Settings › Output | Yes |
| Recordings, About, diagnostics | ⋯ › Settings; About is also on the start screen and the world list | Yes |

## 7. Touch controls

### 7.1 Button pages
The Mac's button model (D-97: groups of buttons, momentary or toggle, tint,
icon, fired through `session.fire`) becomes **pages**. One group is one
page. One page shows at a time, and a horizontal swipe on the buttons
(never the output) turns it, with page dots for orientation.

- **A fixed column, not free placement of buttons.** Buttons are pills sized
  to their labels, stacked above the movement pad and aligned to the edge the
  group is placed by (D-137, D-139). The group moves as a whole; buttons
  don't. BlowTorch's free placement needs a grid editor with rubber-band
  selection, snap settings and per-button pixel sizes. That's the
  customisation surface D-122 rules out.
- **A starter page ships for Aardwolf** for any world without buttons:
  `look`, `scan`, `score`, `inventory`, `equipment` and `affects`. Movement
  moved to the pad (D-137).
- **Buttons are edited in one place: ⋯ › Scripts › Buttons** (D-143), like
  triggers, aliases and timers: add, edit, delete and reorder buttons and
  pages, with label, command, toggle, drag-off flip, tint, icon and an
  optional key. The tray only shows and fires them; it no longer edits in
  place (D-143 replaces ⚖︎ Q1's long-press sheet).
- **Buttons take the place of macros on iOS** (D-143). A button may carry a
  key, which fires it from a hardware keyboard as a macro's key does on the
  Mac. The Mac's macros arrive with the setup as a *Macros* page of buttons,
  keeping their keys.
- **Buttons and scripts agree.** A button fires exactly as typing its command
  would, as on the Mac (DESIGN.md §3.5). Plugins drive buttons through the
  same scripting API (D-97).

### 7.2 Movement
Movement is the most frequent touch action, so it's always on screen and
reachable with one thumb. **Settled by D-137 after the first iPad sitting:**
a built-in pad in the bottom-right corner, a compass cross with look in the
centre and up and down in the corners, its keys dimmed where the room has no
exit and marked where a door is closed. A tap on a marked key opens the door
and walks through; dragging off a key only opens it (D-147). A fixed row under
the pad holds the room's other custom exits, one tap each. An exit the map
doesn't have shows as "other ?": a tap asks the game its name and offers to map
it.
The two shipped precedents it was weighed against:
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
  group, channels, character, the map and the text map. Deep work, such as
  the Plugins and Worlds screens, happens in full sheets reached from the ⋯
  menu.
- **The setup comes from the Mac** (D-140, D-142): *Export for iPhone and
  iPad…* writes one `.proteles` file with the worlds, scripts, plugins, map
  and databases; opening it on the device, or *Import from Mac…* on the
  world list or in the ⋯ menu, asks before replacing this device's setup
  and keeps a backup. The Mac's buttons come too, and its macros become a
  page of buttons (D-143). Passwords and the keypad stay per device; a
  world with no password here is marked in the list.
- **Lenses (I6) are peeks too:** cards over the scrollback, opened from the
  rail, acted on while the game goes on, with the stream one gesture away
  (LENS_DESIGN.md §1, D-139).

## 9. Anti-patterns (iOS additions)

On top of DESIGN.md §7:

- Gestures on the output that can fire by accident (swipe-to-move, edge pans
  on the stream).
- Panning the window for the keyboard instead of resizing the output.
- Controls under 44 pt.
- Panels docked at a screen edge, taking it from the thumbs (D-139).
- A manual "I have a hardware keyboard" setting.
- Free placement of individual buttons. Moving whole groups of controls, in
  an arrange mode, is the player's ergonomics (D-139).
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

*Revisited after the first I5 sitting (D-139):* answers 4 and 5 are replaced
by peeks on both devices, and the controls became movable groups. The
research behind it is in `docs/plans/I5_PANELS_RETHINK.md`.

**A correction made with this document** (port plan v0.11): the plan's §1.2
credited BlowTorch with "long-press-anywhere buttons" and called it Aardwolf's
official Android client. Its source shows neither. A long-press on a button
opens its grid editor, a long-press on empty output starts text selection, and
its auto-create setting is stored but never read (`buttonwindow.lua`,
`buttonserver.lua`). Its repo has an Aardwolf-branded build target
(`BT_Aard`, last commit 2018), which isn't evidence of an official client.
