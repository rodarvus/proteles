# I4 — The movement pad: proposal

Status: **approved** 2026-12-14, all questions as recommended (§8); D-137,
amending D-136 (2). Issue #98.

## 1. What this replaces, and why

D-136 (2), verbatim: "**movement is a compass of ordinary buttons** on the
first page of a shipped Aardwolf starter page, not a radial pad".

I4 shipped that as six buttons in a row: N, E, S, W, U, D. The user's verdict
from the first iPad sitting (2026-12-14): the buttons are hard to hit, a row
of letters is "the wrong language" for movement, and the whole tray "feels
like something from 15–20 years ago". Of three shapes drawn for judgement
(a spatial pad, a drag pad, exit chips), the user chose **A, the spatial pad,
with missing exits dimmed**.

## 2. What I found

- **The exits are already modelled.** S0b's `RoomExits` (actionable state,
  `docs/plans/S0B_ITEM3_PROPOSAL.md`) merges three sources:
  - `room.info`, which lists the compass exits but none in an unmappable
    room;
  - the `{exits}` line, which lists them there too and marks a closed door,
    `(east)`;
  - the Mapper's custom exits.

  It reaches iOS through the shared `AppSession.actionableState`. **`room.info`
  alone isn't enough:** in the user's recording the Camp Room's `room.info`
  had `"exits": {}` while its `{exits}` line read `north east south up down`.
  Dimming from `room.info` would have dimmed every key.
- **Aardwolf has no diagonal movement** (the keypad default leaves 1/3/7/9
  unbound for the same reason), so the cross is four keys plus up and down.
- **Flip already exists** on buttons (drag off to send a second command), and
  the starter page uses it to open doors.

## 3. The design

### The pad

```
        ┌────┐        ┌────┐
        │ N  │        │ U  │
   ┌────┼────┼────┐   ├────┤
   │ W  │look│ E  │   │ D  │
   └────┼────┼────┘   └────┘
        │ S  │
        └────┘
```

- **A compass cross** with **look** in the centre, and **up/down** as a
  column beside it. *Changed after the first sitting with the pad:* up sits
  in the corner beside north and down in the corner beside south, which
  saves a column and matches what players know from other clients.
- **Keys are 52 pt square** with 4 pt gaps; the pad is about 164 × 164 pt.
  That's bigger than the 44 pt minimum on purpose: the user's complaint was
  aim.
- The pad's position never changes, so the thumb learns where north is.
- **Tap** moves.
- **Drag off a key** opens the door that way (`open north`), as the starter
  page's flip did.
- **The centre is look**, the most frequent non-movement command.
- **Exits from `RoomExits`:**
  - a direction with no exit is **dimmed, but still tappable** (the game
    answers, and the state may be stale for a moment after you move);
  - a **closed door** shows a small door mark on its key (Q2);
  - with no room yet (before login), nothing is dimmed.
- **Feedback:** the same light haptic as the tray buttons. A key darkens while
  pressed, and shows the flip's label while the finger is off it.

### Where it sits

- **iPhone, portrait:** in the tray, under the right thumb. The action
  buttons fill the space to its left.
- **iPhone, landscape:** the tray drops to the pad's height, still on the
  right.
- **iPad:** the pad in the bottom-right corner and the actions in the
  bottom-left, so a two-handed hold reaches both and the middle of the screen
  stays output.
- **A narrow iPad window** (Stage Manager, Split View) gets the iPhone shape,
  as DESIGN_IOS.md §5 already says for the whole layout.
- **The keyboard rule is unchanged:** the tray, pad included, steps aside
  while the on-screen keyboard is up.

### The action buttons

- **Pills sized to their label**, never shrunk; "inventory" reads as
  "inventory". They wrap to the rows the tray has, and a page with more
  scrolls inside its area.
- **Pages:** swipe on the action area (not the pad) to turn the page; the
  dots stay.
- Flip, the long-press editor, adding a button and toggles all work as now.

### The starter page

The pad does movement, so the starter page loses its six direction buttons
and keeps `look`, `scan`, `score`, `inventory`, `equipment` and `affects` (Q1).
A world already given the old starter page has its six directions removed,
but only where each is still exactly as shipped (same label, command and
flip). A direction the player edited stays.

### Accessibility

Each key is a button labelled with its direction and state ("North",
"North, no exit", "East, door closed"). Flip is a custom action ("Open
north"). The pad joins the accessibility-audit UI test.

## 4. What does not change

- The button model, its editor, the scripting API, plugin buttons, flip on
  ordinary buttons.
- Keyboard handling, the field, the shortcuts bar.
- The hardware keypad layer and Navigation Mode.
- The Mac.

## 5. Options considered

- **B, a drag pad:** rejected by the user's choice. It's one large target,
  but a gesture to learn rather than buttons you can see.
- **C, exit chips:** rejected as the main control, because the layout moves
  every room. Its real advantage, custom exits like `enter portal`, is
  noted for later (Q4).
- **Keeping movement as ordinary buttons on a 3×3 page:** it would get the
  cross shape, but not exit awareness, a fixed position or bigger keys
  without special-casing the generic grid anyway.

## 6. Impact

- **Data:** worlds seeded with the old starter page lose its six unedited
  direction buttons, once.
- **Performance:** the pad redraws when the room's exits change (one
  actionable-state snapshot per room), not per line.
- **What could regress:**
  - the tray's height on iPhone, since the pad sets a minimum;
  - page swipes, which now live only on the action area.

## 7. Verification

- **The Simulator, against the local test server**, extended with a few
  scripted rooms that send GMCP `room.info` and `{exits}` lines (one
  unmappable, one with a closed door):
  - dimming follows the exits;
  - a closed door shows its mark;
  - tap moves, a drag off a key opens the door, the centre looks;
  - the starter-page migration leaves an edited direction alone;
  - both orientations, and the iPad's two corners.
- **Unit tests:** the key states from `RoomExits`, and the migration.
- **The accessibility audit** covers the pad.
- **On the iPad:** your judgement of aim and feel, in real play.

## 8. Questions (answered 2026-12-14: all as recommended)

1. **The pad as a built-in control**, not six editable buttons, with the
   starter page and its migration as in §3 *(recommended)*? Or keep
   movement as buttons and only restyle them?
2. **A closed door:** tapping its key sends the direction (the game says the
   door is closed) and dragging off opens it, with the key marked
   *(recommended)*? Or tap opens the door and then moves?
3. **Handedness:** the pad on the right only *(recommended, D-122)*, or an
   option to put it on the left?
4. **Custom exits** (`enter portal` and the like): left for later, tracked
   in their own issue *(recommended)*? Or shown now as extra keys beside the
   pad?
5. **The centre key:** look *(recommended)*, or something else (`scan`,
   `exits`)?

**Answers:** 1. a built-in pad, with the starter page and its cleanup as in §3.
2. a closed door's key moves on tap and opens on drag-off, and is marked.
3. right side only. 4. custom exits later, in their own issue. 5. look in the
centre.
