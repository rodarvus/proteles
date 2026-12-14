# I4 — Command input & touch controls: proposal

Status: **approved** 2026-12-14, all questions as recommended (§9). Issue #98. Designed against
[`docs/DESIGN_IOS.md`](../DESIGN_IOS.md) (D-136).

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b, verbatim:

> **I4 — Command input & touch controls** (#98).
> The real command field (history recall, completion, ghost hint — engines
> reused), keyboard accessory row (history/complete/arrows/common commands),
> the command-button bar ported as touch button pages (D-97 model + the
> BlowTorch lesson), iPad hardware-keyboard shortcuts.
> *Exit:* comfortably playable with thumbs; iPad playable at a desk.

D-136 adds three things to this phase:
- buttons are editable on the device, in a sheet reached by long-pressing a
  button;
- movement is a compass of ordinary buttons on a shipped Aardwolf starter
  page;
- a button gets an optional second command, sent by dragging off it.

**My reading.** I4 makes the session screen playable without typing whole
commands. That means four things:
- the field remembers and completes;
- a row on the keyboard carries what the keyboard lacks;
- a tray of buttons replaces most typing when the keyboard is down;
- an iPad with a hardware keyboard plays like the Mac.

Panels, the HUD and the iPad dock are I5. I4 builds the bottom of the
screen, and I5 builds the rest.

## 2. What I found

- **The engines are pure and already shared.**
  - `CommandHistory` (recall with draft preservation, dedup, 1,000 entries) and
    `CompletionVocabulary` (word completion, ghost suffix, per-verb argument
    sources, channel-aware recipients) live in MudCore.
  - `InputCompletion` finds the current word.
  - None of them needs changes.
- **The Mac's glue around them is not shared.**
  - The Tab-cycle bookkeeping (candidates, index, cycling) sits in the macOS
    field's `NSTextView` coordinator.
  - The vocabulary is assembled in the macOS app target
    (`ContentView+Completion.swift`): GMCP group and room nouns, recent output
    words, the bundled Aardwolf verbs, alias verbs, plugin commands, and exits,
    spells, areas and items as argument sources.
  - Its inputs mostly live in MudAppCore already (`SessionLiveState`'s recent
    lines, item and plugin-command caches). The assembly itself is what's
    stranded.
- **The iOS field is I1's stopgap.** It's a single-line `UITextField` that
  sends and clears, with every text-altering feature off. It has no history,
  completion, ghost or macro keys, and doesn't read the session's input edits
  (scripts can set the command line through `session.commandInputEdits`).
- **The button model is ready for pages.** `ButtonBar` → `ButtonGroup` →
  `CommandButton` (momentary or toggle, tint, icon, a hotkey badge) is
  persisted per character in `ScriptStore`. `ScriptsModel` fires buttons
  through `session.fire`, applies plugin `ButtonCommand`s, and already has the
  add/delete/move/edit operations the editor needs. All of it builds on iOS.
  The Mac's `CommandBarView` is a panel (segmented group tabs and an adaptive
  grid) and isn't the tray's shape.
- **Hardware-key macros use Mac key codes.**
  - `KeyChord` stores macOS virtual key codes. `MacroKeyDispatch` resolves a
    chord through macro → keypad → button hotkey (D-102), including Navigation
    Mode's bare-key movement.
  - On iOS a hardware key arrives as a `UIKey` with a USB HID usage code, so
    reusing the layers needs a translation table from HID usage to the Mac code.
  - A keypad default ships (`Keypad.defaultNavigation`).
- **Finding: the command field doesn't know when the game has turned echo
  off.** `SessionController` tracks echo (`serverEcho`) and now keeps passwords
  out of recordings (`b33bd0fe`). But the field shows a password in clear as
  it's typed, and records it in history, so ↑ recalls it. That's true on the
  Mac today, from reading `CommandField.submit()`. I haven't seen it in a
  recording, because recordings now redact it. On iOS, history persisted to
  disk (Q4) would write the password to the device.

## 3. What changes

### A. Shared groundwork (its own commit, no behaviour change on the Mac)
- **The vocabulary assembly moves into MudAppCore** as a builder both apps
  call. The Mac's `makeCompletionVocabulary()` becomes a call to it. This is
  code motion, like I0b's.
  - Its inputs are passed in: GMCP state, scripts, live caches, and S&D's area
    keys.
  - Area keys are empty on iOS until S&D arrives in I8.
- **A small pure `CompletionCycle` value type in MudCore**: candidates, index,
  forward and back, end. iOS uses it from the start. The Mac field keeps its
  own copy; adopting the shared type there is a later tidy-up, not I4's
  business.

### B. The command field
- **History.** A ↑ button in the input bar recalls through `CommandHistory`
  (draft kept, ↓ returns). Long-pressing ↑ opens a menu of the last 20
  commands; tap one to put it in the field. History belongs to the session
  model, not the field, so it survives the keyboard showing and hiding and the
  view being rebuilt. Persistence: Q4.
- **Completion and the ghost hint.**
  - A grey ghost suffix shows the best completion as you type, from the shared
    vocabulary; it only shows hints, never alters what's sent.
  - On touch, the accessory row shows the top three candidates as chips; tap
    one to complete the word (Q1).
  - On a hardware keyboard, Tab and Shift-Tab cycle as on the Mac, → accepts
    the ghost, and Esc ends a cycle.
- **Stash** (MUDRammer's): a key that swaps the current draft with a stashed
  one, for when a tell comes in mid-command.
- **Script edits.** The field applies `session.commandInputEdits`, like the
  Mac's field: replace, paste, select. A `replaceInput` button or macro puts
  text in the field without sending it.
- **Echo off** (Q5): while the game has echo off, the field becomes
  secure entry (bullets, no keyboard learning). The line skips history,
  completion and the ghost.
- Still single-line. A pasted block of several lines isn't sent line by line
  as on the Mac (§5).

### C. The keyboard accessory row
- Rides on the software keyboard. It holds the history ↓ key (↑ is in the input
  bar), the completion chips, stash, ⌨︎↓ (hide the keyboard), and a short
  scrolling run of the symbols games use that the iOS keyboard buries:
  `' " ; : / \ - = + ( ) @ # *`.
- Its contents are fixed in V1 (D-122).
- With a hardware keyboard, iOS hides the software keyboard. The row hides too,
  because the keys already do its job.

### D. The button tray (D-97 pages)
- **Where.** A tray between the output and the input bar, visible while the
  software keyboard is down. On iPad with a hardware keyboard it stays visible.
  The keyboard rising hides it, and lowering the keyboard brings it back.
- **Pages.** One `ButtonGroup` is one page. A horizontal swipe on the tray
  (never on the output) turns the page, and dots show where you are. Buttons
  flow into a fixed grid sized to the tray's width, at least 44 pt each.
  - The tray's height fits two rows on iPhone portrait and one in landscape.
  - A page with more buttons scrolls vertically inside the tray.
- **Firing.** A tap fires through `ScriptsModel.fireButton`, exactly as on the
  Mac, with a light haptic tick. Toggle buttons show their state.
- **Flip** (D-136 (3)): `CommandButton` gains an optional `flip` action, decoded
  tolerantly so older files load unchanged.
  - Pressing a button that has a flip action and dragging off it shows the
    flip label and a haptic tick; releasing off the button sends the flip
    command. Sliding back cancels the flip.
  - Buttons without a flip action ignore the drag.
  - VoiceOver gets the flip as a custom action.
- **The starter page** (Q2): a world whose character has no buttons gets an
  Aardwolf page, so the tray is never empty.
- **Editing on the device** (D-136 (1)).
  - Long-pressing a button opens a sheet: label, command, flip label and
    command, toggle off-command if it's a toggle, Delete.
  - A + cell at the end of each page adds a button; reorder is drag in the
    sheet's list view of the page.
  - Tints, icons and new pages stay with the Mac's editor (they arrive with
    I8's import).
  - The sheet uses `ScriptsModel`'s existing operations.

### E. iPad hardware keyboard
- **Field keys:** ↑/↓ history, Tab/Shift-Tab completion, → accept the ghost,
  Esc end a cycle, Return send. These are `UIKeyCommand`s with priority over
  the text field's own handling, so ↑ recalls instead of moving the caret.
- **The user's key layers:** macros, the keypad grid and button hotkeys resolve
  through the same `MacroKeyDispatch` as the Mac, via a pure HID-usage →
  Mac-key-code table in MudCore with tests. The default keypad works on an
  external numpad. Navigation Mode, for bare-key movement on an empty line,
  is a toggle in the ⋯ menu with the Mac's shortcut, ⌥⌘N.
- **The menu bar:** iPadOS's menu bar lists the session's commands with their
  shortcuts, matching the Mac's where the command exists on iOS:
  - Connect ⌘K;
  - Navigation Mode ⌥⌘N;
  - text size ⌘+ / ⌘− / ⌘0.
  Holding ⌘ shows them, the iPadOS way of discovering shortcuts.

## 4. What does not change

- **The Mac's command field** and its behaviour; the macro, keypad and
  `MacroAction` models; D-102's precedence.
- **The scripting API for buttons** (`Button.add/toggle/state/remove`). It
  doesn't learn flip in I4.
- **The Mac's button editor and panel.** They don't show flip yet (Q3).
- **The output view, panels, HUD, dock and lenses** (I3, I5, I6).
- **Mac import of buttons, macros and keypad** (I8). Until then the iPad's
  layers hold only what's made on it plus the defaults.

## 5. Options considered

- **Extract the Mac field's whole coordinator into a shared editor**, both
  fields on one state machine. Rejected for I4: it rewrites a stable Mac field
  for no Mac benefit. The pure engines are already shared; only the cycle
  bookkeeping is duplicated, and A makes the iOS side a tested value type.
- **A `UITextView` field for multi-line paste.** Rejected for now:
  `UITextField` gives secure entry for free and a predictable single-line
  height. Pasting a block of commands is rare on a phone; it can come later.
- **BlowTorch-style buttons over the output.** Rejected by DESIGN_IOS.md §3.1:
  the stream stays clear, and the tray sits below it.
- **A radial movement pad.** Rejected by D-136 (2).

## 6. Impact

- **Hot paths:** nothing in I4 runs per inbound line or per frame. The ghost
  recomputes per keystroke from the vocabulary, which harvests recent output
  words. The Mac does the same on every keystroke without trouble. If a
  keystroke stalled, I3's main-thread watchdog would log it, and I'll watch
  for that in the iPad sitting.
- **The Mac:** A is code motion with its existing tests. The flip field and
  the HID table are additive, and nothing else on the Mac changes.
- **Data:** `CommandButton` gains an optional field. Older button files load
  unchanged, and the Mac round-trips the field through its Codable model
  without showing it.
- **What could regress:**
  - the Mac's completion, if the move changes the vocabulary (tests pin it);
  - the iOS field's I1 guarantees (no autocorrect or smart punctuation, an
    empty Return sends);
  - the accessibility audit, if a new control lands unlabelled.

## 7. Verification

**Simulator first, by me** (iPhone 17 Pro sim and the local fake MUD):
- history, the long-press menu, completion chips, the ghost, stash, script
  edits;
- secure entry when echo goes off;
- the tray, page turns, flip, the editor sheet and the starter page;
- with the Simulator's hardware keyboard: ↑/Tab/→/Esc, macros, the keypad,
  Navigation Mode and the menu-bar shortcuts.

Unit tests:
- `CompletionCycle`;
- the HID table;
- flip's Codable round trip and tolerant decode;
- the vocabulary builder, against the Mac's current output;
- the starter-page seeding;
- history persistence and its exclusions (Q4).

The accessibility audit covers the tray, the accessory row and the editor
sheet.

**Then one iPad sitting** for what the Simulator can't show:
- thumbs on real glass: tray reach, flip feel, haptics;
- the iPad at a desk with a hardware keyboard (Q6).

The exit is the user's judgement on those two.

## 8. Order of work

1. A (shared vocabulary and `CompletionCycle`); the Mac gates.
2. B and C (field and accessory row).
3. D (tray, flip, starter page, editor).
4. E (hardware keyboard).
5. Simulator pass, then the iPad sitting.

Each is its own commit after the gates, and nothing is pushed until the
sitting.

## 9. Questions (answered 2026-12-14: all as recommended)

1. **Completion on touch:** candidate chips on the accessory row, tap to
   complete *(recommended)*, or a Tab key that cycles, as on the Mac? A
   hardware keyboard gets Tab cycling either way.
2. **The starter page:**
   - **Seeding:** written into the character's button bar the first time
     it's empty, so it's editable like any page *(recommended)*, or shown
     only until the player adds a button?
   - **Contents:**
     - N, E, S, W, U, D, each flipping to `open <dir>`;
     - then `look`, `scan`, `score`, `inventory`, `equipment`, `affects`;
     - change any of these.
3. **Flip on the Mac:** model only for now, with the Mac's editor gaining the
   field when I8 brings Mac buttons to the iPad *(recommended)*, or the Mac
   editor field in I4?
4. **Command history across launches:** iOS can end a suspended app, so
   history kept only in memory (the Mac's behaviour) is often lost. Persist it
   per character on iOS, excluding echo-off lines and masked commands
   *(recommended)*, or keep it in memory like the Mac?
5. **Echo-off input:** secure entry and no history while echo is off, on
   iOS in I4 *(recommended)*, with an issue filed for the same fix on the
   Mac? Or both platforms in I4?
6. **The desk half of the exit:** do you have a hardware keyboard for the
   iPad (Magic Keyboard or Bluetooth), and does it have a numeric keypad?

**Answers:**
1. Candidate chips on the accessory row.
2. The starter page is seeded into an empty button bar, with the contents as
   listed.
3. Flip lives in the model only; the Mac's editor gains it with I8.
4. History is persisted per character on iOS, without echo-off lines or
   masked commands.
5. Echo-off handling lands on iOS in I4, and an issue tracks the Mac.
6. Open until the iPad sitting.
