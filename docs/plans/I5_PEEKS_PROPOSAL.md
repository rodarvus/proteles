# I5 — peeks, movable controls, vitals above the input: proposal

Status: **approved** 2026-12-14, all questions as recommended (§9, D-139).
**Revised after the second sitting** (2026-12-14, recorded in D-139): the
room peek was removed (room information returns as a lens, #100); group and
character cards fit their content instead of taking two sizes; the command
field got a visible box. The history button stays as built. Issue
#99. Revises D-138 after the first I5 sitting; the research and discussion
are in [`I5_PANELS_RETHINK.md`](I5_PANELS_RETHINK.md).

## 1. Scope, and what this revises

I5's scope in the port plan is unchanged: "Six-bar HUD, chat panels, group
panel, room info; the iPhone stream-first layout … and the iPad panel-dock
layout …; layout persistence per world. *Exit:* daily-drivable on iPad;
iPhone good for a commute session."

Two phrases in it no longer hold, and this proposal says so rather than
re-scoping quietly:
- **"the iPad panel-dock layout"** becomes peeks on both devices; the user
  rejected the dock after playing with it (it pushed the thumb controls
  inward).
- **"layout persistence per world"** splits: the open peek and its size stay
  per world; where the controls sit is saved per device, because it's about
  the player's hands, not the game world (the user's direction).

**Decisions revised** (the new D-139 records each):
- D-136 (4), *iPhone panels are sheets with detents*: panels become peek cards
  on the iPhone too.
- D-136 (5), *the iPad dock is one trailing column*: withdrawn.
- D-137 (1), *the pad in a fixed place, bottom-right*: the pad and buttons
  become one movable group; the default is bottom-right on iPhone and top-right
  on iPad.
- D-138 (1), *the HUD under the navigation bar*: it moves just above the input,
  and the iPhone strip is no longer a button.
- D-138 (4) and (5): the dock's height sharing and the dock fields of
  `SessionLayout` go.
- DESIGN_IOS §3.2 ("the top carries what you read: status"), §4, §5, §7.1 and
  §9 ("free-placement layout editors") are amended: groups of controls move,
  individual buttons don't.

Kept from D-138: the four panels (channels, group, room, character), the
read-only room panel, and the A/B measurement before I5 closes.

## 2. The design

**Peeks.**
- A **peek rail** of four translucent round buttons (44 pt): Channels, Group,
  Room, Character. Channels shows its unread count (from `ChatModel.unread`,
  which exists).
- Tapping a button opens that panel as a **peek card**: a dark, slightly
  translucent card beside the rail, growing toward the screen's centre. One
  card at a time; tapping another button swaps it; tapping its own button, or
  swiping the card away, closes it. No timers.
- The card is **non-modal**: the output, the pad, the buttons and the input
  all keep working while it's open.
- **Two sizes**, compact and tall, switched by dragging the card's edge.
  Opening Channels marks it read.
- Lenses (I6) will be peeks too; nothing lens-specific is built here.

**Movable groups.** Two groups: the **action group** (the button column with
the pad beneath it) and the **peek rail**.
- Moved in an **arrange mode** from the ⋯ menu. Each group shows a handle;
  dragging snaps to the edges, the corners and the centre lines; Done saves;
  Reset restores the defaults.
- Saved as **its nearest corner plus an offset** in fractions of the output
  area, clamped so a group stays whole and clear of the navigation bar, the
  vitals and the input. Corner anchoring keeps a placement through rotation
  and Stage Manager resizes.
- Saved **per device**. Defaults:

  | | Action group | Peek rail |
  |---|---|---|
  | iPhone | bottom-right | bottom-left, above the vitals |
  | iPad | top-right | top-left |

- **The keyboard:** a group hides only while the keyboard would cover it.

**The vitals** sit just above the input, as on the Mac. iPad: the full row
with labels. iPhone: thin bars, read by VoiceOver as one element; the numbers
are in the Character peek.

## 3. What changes

- **MudCore, pure and tested:**
  - `ControlPlacement`: a corner and a fractional offset; `frame(for:in:)`
    clamps a group's size into the allowed area; `snapped(…)` snaps a dragged
    position to edges, corners and centre lines within a threshold; `Codable`
    and tolerant.
  - `ControlLayout`: the two placements, with per-idiom defaults; load/save
    in `UserDefaults` under one device-wide key.
  - `SessionLayout`: drops the dock fields; keeps the open peek and a size per
    panel; old saved layouts decode, their dock fields ignored.
- **MudUI (iOS):**
  - `PeekRail`, `PeekCard`, and `ArrangeOverlay` (handles, snap guides, Done,
    Reset).
  - `ButtonTrayView` becomes the action group, placed by its container.
  - `SessionHUD`: the iPhone strip stops being a button.
  - `CommandInputBar`: the panels button goes.
- **The app:** `SessionScreen` lays the groups and the card over the output
  from the placements, and puts the HUD above the input. The dock, its
  divider, the sheet and the dock toggle are removed.
- **Docs:** D-139; the DESIGN_IOS amendments in §1; the port plan's I5 line
  annotated; D-138's proposal marked as partly superseded.

## 4. What does not change

- The Mac.
- The panels' content: `ChatView`, `GroupPanel`, `InfoPanel` and the room
  panel, with the iOS fixes from the first I5 build.
- The pad's behaviour, the buttons, the editor sheet, the command field and
  history (I4).
- No map (I7), no lenses (I6), no Search-and-Destroy or Consider panels (I8).
- One session window.

## 5. Options considered

- **The docked column:** rejected in play (I5_PANELS_RETHINK.md §1).
- **A row of buttons along the bottom (Mudlet's phone layout) or one
  panels button with Apple's sheet:** superseded by movable groups. A player
  can put the rail along the bottom if they want.
- **Moving each button individually:** ruled out by D-122; groups move, as the
  user asked.
- **Long-pressing a group to drag it in play:** rejected. Long-press and
  drag are already taken by the buttons and the pad, and MUDRammer removed a
  gesture for opening by accident.
- **Liquid Glass for the cards:** see §9 Q1.

## 6. Impact

- **A translucent card over a live output is a per-frame cost.** Text keeps
  arriving under it, and a blurred material redraws whenever what's under it
  changes. Hence §9 Q1, and the measurement below.
- The output **keeps its full width**: nothing docks, so no rewrapping when
  panels open.
- The newest output is uncovered on the iPad by default; on the iPhone the
  action group stays bottom-right, as today.
- **Accessibility audit:** text over a translucent card over text is the
  likeliest contrast failure. Each card, the rail and arrange mode join the
  audit.
- **What could regress:** I4's keyboard rule (now per group, not all or
  nothing); the starter page and pad behaviour if `ButtonTrayView`'s
  extraction slips.

## 7. Verification

**Measurement plan (agreed before building; deferred by the user on
2026-12-14 to #119, to run once I7 and I8 make play real):**
- A/B on the iPad against a same-day Release control (`e9880546`): about ten
  minutes of fighting each, compared per kill on slow frames and `UI stall`
  notes, near-kill against elsewhere.
- One run with a peek card open over the fight.
- Pass: no more slow frames or stalls per kill than the control.

**Also:**
- Unit tests for `ControlPlacement` (anchoring, clamping, snapping, rotation,
  round-trip) and the reshaped `SessionLayout`.
- Simulator checks on iPhone and iPad: each peek, the two sizes, arrange
  mode and Reset, rotation, a narrow Stage Manager window, the keyboard rule.
- The audits.
- A sitting on the iPad before anything is committed.

## 8. Order of work

1. `ControlPlacement`, `ControlLayout` and the `SessionLayout` reshape, with
   tests.
2. The HUD above the input; the dock and sheet removed.
3. The action group extracted and placed by `ControlPlacement`, defaults per
   device.
4. The peek rail and cards.
5. Arrange mode.
6. Docs (D-139, DESIGN_IOS), the audits, an install for a sitting; the A/B.

## 9. Questions (answered 2026-12-14: all as recommended)

1. **The card's material:** a dark fill at about 90% opacity, no blur
   *(recommended: the output stays faintly visible, as you wanted for the
   buttons; it's far cheaper to redraw over a live stream; and it reads more
   reliably)*? Or Apple's Liquid Glass, the system look, with blur?
2. **Group's attention badge** (a dot when a groupmate is badly hurt): leave it
   for a follow-up issue *(recommended: "badly hurt" needs a threshold
   decision of its own, and S0a's events are the right source)*, or build it
   now with a fixed threshold?
3. **Where a card opens:** beside the rail, growing toward the centre
   *(recommended: wherever the rail is, the card stays near your thumb)*? Or
   always in the same place, such as the top-centre?
