# Consider as a peek, and custom exits under the pad — proposal

Two iOS steps proposed together, because both put room information a tap
away and both are small. Neither depends on the other; they touch different
files apart from the iOS session layer.

## 0. Scope, as written

**Consider** has no plan entry. The user's words (2026-12-17): "We haven't
ported the Consider window. Needs to be done."

**Custom exits** is #115, verbatim:

> The iOS movement pad (D-137, `docs/plans/I4_MOVEMENT_PAD_PROPOSAL.md`)
> shows the six compass directions, dimmed where the room has no exit. Custom
> exits (`enter portal`, `climb tree`) are left for later.
>
> S0b's `RoomExits` already knows them: the Mapper's custom exits for the
> room, and whether the room's `{exits}` line shows `other` (a custom exit
> exists, mapped or not).
>
> To decide: how they appear beside a fixed-position pad without making its
> layout move from room to room (the reason exit chips were rejected as the
> main control), for example a single key that lists the room's custom exits.

The user's words (2026-12-17): "In addition to N/S/E/W/U/D, we should
probably offer buttons for _known_ custom exits, for a room. Potentially
under the directional buttons."

## 1. What I found

### Consider

- **The feature already runs on iOS.** `ConsiderFeature` is registered by
  `AppSession` on both platforms, so `conw`, `conwall`, keywords and the
  automatic refresh all work on the iPad today. Only the view is missing.
- **The Mac panel is shared code** (`MudUI/Consider/ConsiderPanelView`, no
  platform gate), but it's built for a pointer: rows about 20 pt tall,
  borderless icon buttons, and tooltips that iOS never shows.
- **The automatic refresh is off in your main world** (`"auto":"off"` in its
  saved module state), and the iPad probably imported that (not checked on the
  device). So no recording this month
  shows Consider sending `consider all` on its own. The last one that did was
  on 2026-12-10.
- **The panel can't tell "no mobs here" from "not considered yet".** Both
  show "No mobs here." With the automatic refresh off, every room you enter
  says that until you refresh.

### Custom exits

The Mapper's custom exits live in each character's map overlay. Counted
across your three characters' overlays:

| | Character A | Character B | Character C |
|---|---|---|---|
| Custom exits | 1,793 | 3,103 | 289 |
| Door openers (`open east;east`, `open trapdoor;up`) | 1,714 | 1,707 | 76 |
| From anywhere (`*` portals) | 4 | 85 | 6 |
| **Real custom exits** (`enter painting`, `climb down cliff`, …) | **75** | **1,311** | **207** |
| Rooms with any | 73 | 1,017 | 170 |
| Rooms with one | 72 | 867 | 151 |
| Most in one room | 3 | 11 | 6 |

- **96% of character A's "custom exits" are door openers** the Mapper saved
  for its own walks. When a custom command and a plain direction reach the
  same room, the Mapper always walks the custom command, because the bare
  direction bounces off the door (`Pathfinder.prefers`). The pad doesn't: its
  key sends the bare direction, which fails at a closed door.
- **How doors look in play** (79,230 room visits with an `{exits}` line, in
  the latest 250 Mac recordings, against the maps as they are now):
  - A door was shown closed 12,752 times. The map had an opener for 6,497 of
    them (51%), and nothing for the other 49%.
  - Where the map had an opener, the door was closed 6,497 times, already
    open 4,252 times, and not listed by the game at all 921 times.
- **Most rooms have one real custom exit**; a few have up to 11.
- **Commands can be whole scripts**:
  `buy 2;run wn;board;run 3e;give 'ticket texas' conductor`, and some embed
  `wait(N)` pauses that only the Mapper's paced walk understands.
  Sent as typed, a `wait(4)` would reach the game as a command.
- `RoomExits` already carries the room's custom exits with their commands and
  destinations, and `otherShown` when the game lists an `other` exit.

## 2. What changes

### A. The Consider peek

- **A seventh peek, Consider**, on the rail after Search & Destroy, with the
  Mac's icon (`list.bullet.rectangle`). The card fits its content, like
  Group and S&D.
- **A touch view, `ConsiderPeek`** (MudUI, iOS), over the existing
  `ConsiderPanelModel`, as `SearchAndDestroyPeek` sits over S&D's model.
  - Each mob is a full-width row, at least 44 pt tall: its number, aura
    flags, name in its tier colour and the level range. A dead mob is struck
    through, one that left is dimmed, one you've attacked is bold, as on the
    Mac.
  - **Tap a row to attack it** (`conw N`, the default command), as a click
    does on the Mac.
  - **Long press a row** for a menu: the keyword it will use and where that
    keyword came from (yours, S&D's, guessed), then Look and Consider for
    that mob.
  - **Header:** refresh (↻) and the automatic-refresh switch (⚡). Attack
    All (`conwall`) moves into the card's ⋯ menu, as S&D's extras did, so a
    stray tap can't start a sweep.
- **"Not considered yet" is told apart from "no mobs".** `ConsiderSnapshot`
  gains a flag saying whether the list was taken in the room you're in. The
  card then says "Not considered yet" with a refresh button, instead of "No
  mobs here."
- **While the card is open, it keeps itself current**: opening it refreshes
  when the list isn't for this room, and each room you enter while it's open
  refreshes too, whatever the automatic-refresh setting. Closed, the setting
  applies as now. This is a "watched" flag the app sets on the feature; it
  uses the same refresh path as auto mode, so it waits out fights and walks,
  skips safe rooms, and is gagged.
- The Mac panel shows "Not considered yet" too, since it reads the same
  snapshot. That's the only change on the Mac.

### B1. The direction keys open doors (the user's proposal, 2026-12-24)

A key does what gets you through, as the Mapper's walk does:

| The room says | A tap sends | The key shows |
|---|---|---|
| Door closed, the map has an opener | the map's command (`open gate;west`) | the door mark |
| Door closed, the map has none | `open west;west` | the door mark |
| Not listed, but the map has an opener (a hidden door) | the map's command | lit, with the door mark |
| No `{exits}` line for this room, the map has an opener | the map's command | the door mark |
| Door open, or no door | `west` | no mark |
| No exit | `west` | dimmed, as now |

- **The mark means "this tap opens, then walks".** The pad already draws a
  small door on a closed exit, but today it only warns: the tap still fails.
- **An open door gets the plain direction**, unlike the Mapper, which always
  sends its command. That avoids a needless `open` and "The door is already
  open."
- **Dragging off a key still opens without walking.** Where the map names the
  door, it sends that name (`open gate`).
- **A locked door** refuses both commands, so you see two refusals, not one.
- An opener is a custom exit of the form `open <something>;<direction>`.
  Anything longer (`open west;west;south`) is a custom exit of its own.
- **No setting at first.** iOS has no Settings screen, and the plain
  direction can still be typed. A switch can follow if play shows a need.
- This **changes D-137's answer 2** ("a closed door's key moves on tap and
  opens on drag-off").

### B2. Other custom exits, in a row under the pad

- **A row under the movement pad**, as wide as the pad, holding the room's
  real custom exits as buttons. It sits in a **fixed slot that's always
  there**, so the pad never moves from room to room. In a room without one,
  the slot is empty, and the output shows through it like the rest of the
  tray.
- **Up to two buttons fit**. A room with more shows the first one and a "⋯ 3
  more" button that opens a menu with the rest.
- **Labels:** the command itself when it's one short command
  (`enter painting`, `climb tree`). For a script or a long command, the name
  of the room it leads to, from the map, with the full command one long press
  away.
- **Taking one:** a plain command goes out as if typed, so aliases and the
  walk handling apply. One with `wait(N)` goes through the Mapper's paced
  walk, as the Mapper's own `cexit` does, so the pause never reaches the
  game.
- **Left out:** door openers, which are now on the direction keys (B1), and
  the from-anywhere portals, which aren't exits of this room.
- **An exit the map doesn't know:** when the game shows `other` and the
  Mapper has none for the room, the row shows a dim "other ?" button. A tap
  puts `mapper cexit ` in the command line, so you can type the command and
  map it.
- **Pure logic in MudCore**: `MovementPad` decides each key's command and
  mark, and picks, orders and labels the row, all unit-tested.

```
        [ N ] [ U ]               [ N ] [ U ]
  [ W ] [ ◉ ] [ E ]   →     [ W ] [ ◉ ] [ E ]
  [ D ] [ S ]               [ D ] [ S ]
                            [enter painting][⋯ 2]
```

## 3. What doesn't change

- The pad's layout and size. It sits one row higher to make room for the
  slot.
- Movement from the keyboard (typed, or Navigation Mode), on both platforms.
- The Consider feature's parsing, keywords, batch sweep and `conw`
  commands; the Mac panel, apart from the "Not considered yet" wording.
- The other peeks, the S&D card, Rich Exits on the Mac, and the Mapper's
  data.

## 4. Options considered

- **Custom exits in the pad's empty corner** (the cell beside S): one key that
  lists the room's custom exits in a menu. It costs no space and never
  moves anything, but every exit takes two taps, and the key can't say what
  the exit is. Rejected for the row, which shows the exit's name and takes it
  in one tap, as you suggested.
- **A row that appears only when a room has custom exits:** it would push the
  pad up and down from room to room, the reason exit chips were rejected in
  I4.
- **Leaving door openers off the pad** (this proposal's first version):
  rejected by the user. The key gave no sign that the map knew the way, and
  the tap failed at every closed door.
- **Always sending the map's command, as the Mapper does:** simpler, and
  safe if a door closes after you arrive, but about 4 in 10 taps on those
  keys would open a door that's already open.
- **Only where the map has an opener:** leaves about half of closed doors
  failing as they do today.
- **Reusing the Mac's `ConsiderPanelView` as is:** rows too small to tap, and
  tooltips that iOS doesn't show.
- **Turning the automatic refresh on for iOS:** it would change your saved
  setting behind your back. Keeping the card current while it's open gives
  the same result where it matters.

## 5. Impact

- **Behaviour:** a new rail button and a new slot under the pad. While the
  Consider card is open, entering a room sends one gagged `consider all`.
- **Performance:** the row redraws when the room's exits change (once per
  room). The Consider card redraws per snapshot. Nothing per line.
- **What could regress:**
  - A door that closes after its `{exits}` line arrived still looks open to
    the pad, so the tap sends the bare direction and fails, as it does today.
  - The rail grows from six buttons to seven (356 pt tall). On an iPhone in
    landscape it may no longer fit, and the layer hides a rail that doesn't
    fit. I'll check in the Simulator and, if it doesn't fit, let the rail
    scroll.
  - The tray gets one row taller, so on a small iPhone the button column has
    less room before it scrolls.
  - A tap on a Consider row attacks by list position. If the list refreshes
    just as you tap, the position could name another mob. The Mac has the
    same exposure.

## 6. Verification

- **Unit tests:** every row of B1's table, named doors and drag-off; the
  custom-exit picking, ordering and labels (door openers
  left out, scripts labelled by destination, `wait` detected); the snapshot's
  "this room" flag; the watched refresh, including that it waits out fights.
- **The Simulator, against the local test server**, extended with a room that
  has a custom exit, one with three, one with a door opener only, and one
  showing `other` unmapped, plus scripted `consider all` output:
  - the row, its labels, ⋯ more, and the "other ?" hint;
  - Consider: open, refresh, attack, auto switch, Attack All from the menu;
  - both orientations on an iPhone, and the iPad.
- **The accessibility audit** gains the new peek and the row.
- **On the iPad:** your judgement, in real play.

## 7. Questions

Answered 2026-12-24: Consider as proposed; the fixed row under the pad, the
portals left out and the "other ?" hint as proposed; door openers belong on
the direction keys (B1).

Answered 2026-12-24 ("Yes, build it all"), both as recommended:

1. **A closed door the map doesn't know:** the key sends `open west;west`.
2. **A door the game shows open:** the key sends the plain direction.

## 8. Settled while building

- The menu for the rest of a room's custom exits is a **+2** key, not "⋯ 2
  more": both words don't fit beside the first exit.
- **On an iPhone on its side** the row sits beside the pad, on its inner
  side. Under it, the row left no height for the pad, which was hidden.
- **The peek rail scrolls** when it's taller than the output, for the same
  iPhone. Six peeks were already too tall for it there, so it was hidden.
- **A new connection forgets the old list**, on the Mac too, and the card
  waits for the first room before it asks: a `consider all` at the login
  prompt would be taken for a name.
- **"other ?" asks the game** (after the first test on the iPad): the command
  line alone never said what the exit was called, but `exits` does.
