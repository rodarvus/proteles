# S0b item 4 — items: carried, worn, containers, portals

> **Status: approved 2026-12-01 with the recommended answers (Q1–Q5 (a)).**
> Tracking: **#84**.
> Scope: D-121, D-129, `S0B_SCOPE_PROPOSAL.md` §3 item 4.

## 1. The ratified scope, verbatim

From **#84**:

> 4. Items: `invdata` widened to all eight fields (`type` kept: containers,
> portals), `eqdata` parsed, kept current from `{invmon}`; Inventory Serials
> becomes a consumer

From **`S0B_SCOPE_PROPOSAL.md` §3**, approved as D-129:

> 4. **Items: carried, worn, containers, portals.**
>    - Widen the `invdata` row parse to all eight fields (keeping `type`:
>      11 container, 20 portal) and parse `eqdata` from the same row shape.
>    - Keep the model current from `{invmon}` between full lists.
>    - Inventory Serials becomes a consumer.

And from **D-129**: S0b listens and switches no feed on; the model says when
a feed is absent rather than showing empty state as truth; "mostly promotion"
means the parse moves out of its one private consumer, which then reads the
model.

### 1.1 My reading

- **The entity is your items and where each one is:** carried, worn in a
  slot, or inside a container you carry. Its handle is the **objectid**, which
  every command that takes an item accepts.
- **Portals and containers are views, not separate lists:** items of type 20
  wherever they are (carried, the portal slot, a bag), and carried items of
  type 11.
- **Keyring and vault are not in D-121's list.** Inventory Serials' `keyring
  list` and `vault list` keep working as today, on the shared row parser,
  but the model doesn't hold keyring or vault contents.
- **The model sends nothing.** It fills from whatever `invdata`, `eqdata`
  and `invdata <bag>` someone else asks for (Inventory Serials on `i`, dinv
  on its refreshes, you typing them), and from the game's own `{invmon}` and
  `{invitem}` lines.

## 2. What the recordings say (582 sessions, to 2026-11-30)

Script and outputs: the session scratchpad (`item4/study.py`,
`item4/simulate.py`); every number below is from them.

### 2.1 The feeds

| Feed | Lines or blocks | Sessions | Sent by |
|---|---|---|---|
| `{invmon}` | 679,430 lines | 570 | the game, when your setting has it on |
| `{invitem}` | ~161,000 lines | 365 | the game |
| `{invdata}` (carried) | 3,961 blocks, 48,645 rows | 327 | Inventory Serials (`i`), dinv, you |
| `{invdata <bag>}` | 345 blocks, 68,380 rows | — | dinv's refreshes |
| `{eqdata}` | 237 blocks, 6,343 rows | 111 | dinv, you |

- **Every block row parses** as the eight fields: 123,368 rows, none
  malformed, none with a comma in the name. No block was interrupted. The
  largest blocks are 387 rows (carried), 535 (a bag), 29 (worn).
- Of the 570 sessions with `{invmon}`, **324 ever get a full carried list**
  (median 7 lists per session). The rest have only what `{invmon}` and
  `{invitem}` say.

### 2.2 `{invmon}`: action, objectid, container, wear slot

Example: `{invmon}6,3795471599,3629436877,-1`. Actions, as dinv names them
(`dinv_dbot.lua:1740`), with their corpus counts:

| Action | Meaning | Count | Container field | Slot field |
|---|---|---|---|---|
| 1 | removed from a slot (to carried) | 78,901 | -1 | the slot |
| 2 | worn | 93,763 | -1 | the slot |
| 3 | left your inventory (dropped, given, sold) | 16,184 | -1 | -1 |
| 4 | added to your inventory | 159,487 | -1 | -1 |
| 5 | taken out of a container | 92,578 | the bag | -1 |
| 6 | put into a container | 92,683 | the bag | -1 |
| 7 | consumed | 143,213 | -1 | -1 |
| 9 / 10 | into / out of the vault | **0** | — | — |
| 11 / 12 | onto / off the keyring | 1,599 / 1,022 | -1 | -1 |

`{invmon}` names no item. **`{invitem}` does:** it carries the same eight
fields as a block row, and **every one of the 159,487 action-4 lines is
immediately preceded by an `{invitem}` for the same objectid.** `{invitem}`
also arrives alone, 1,164 times, when an item changes in place: `keep`
turning flags `N` into `NK`, for instance. dinv applies it as an item's row
(`dinv_items.lua:5731`). Taking an item out of a bag (5) or off the keyring
(12) is not preceded by one; that item is named only if a list has named it.

### 2.3 Keeping current: does `{invmon}` agree with the next list?

The simulation keeps the carried list, each bag's contents and the worn
slots from `{invmon}` (by the table above), then compares them with each
next full list in the same session:

| | Agree | Disagree | First list (nothing to compare) |
|---|---|---|---|
| Carried, vs the next `invdata` | 3,611 | 11 | 324 |
| A bag, vs the next `invdata <bag>` | 166 | 1 | 177 |
| Worn, vs the next `eqdata` | 126 | 0 | — |

(Sessions with `{invmon}` on. The two Wuroth sessions of 2026-09-03 had it
off: zero `{invmon}` lines, so nothing could be kept current there.)

The 12 disagreements:

- **10 carried and the 1 bag involve items flagged `I` (invisible).** The
  model holds an item the list leaves out, then a later list shows it again.
  In `session-20260925-060200` the list that dropped the `KIM` Key to
  Eternity came right after you typed `canc` (07:41:31), and the key was
  back after you spelled up. So **`invdata` lists only what you can see
  now**, most probably meaning without detect invisible. That's a strong
  correlation, not a confirmed cause (Q2).
- **1 is unexplained:** in `session-20260924-191146` a talisman a mob gave
  you for a goal (22:52:14) left with no `{invmon}` before the 23:03:46
  list. The next list put the model right.

### 2.4 Worn items at login

A fresh login sends an action-2 `{invmon}` for every worn item (29 lines at
12:10:28 in `session-20261130-121025`). In 105 sessions those slots matched
the first `eqdata` exactly. **A "Reconnecting to Game" login sends none**
(`session-20260831-083946`, `-20260921-174507`), and the model can't tell
the two apart without matching prose. So **worn is complete only after an
`eqdata`**; before one, the model knows the slots `{invmon}` has named.

### 2.5 Fields

- **type:** 1–27 as the feeds doc lists, plus **23**, which dinv calls
  "unused" and `help invdata` doesn't list. It's the commonest `{invitem}`
  type (78,238: feathers, tip pouches). It's kept as a number with no name.
- **wear slot:** -1 when not worn; otherwise 0–33 by dinv's table
  (`dinv_data.lua`). 31 is the portal slot, the commonest by far, from portal
  swaps.
- **timer:** -1 for most items; seconds for timed keys (1,209,600 =
  14 days; the Key to Eternity's ran 52,181 → 52,168 over 12.4 s).
- **name:** as sent, with `@` codes and any trailing space.

### 2.6 Inventory Serials today

`InventorySerialsPlugin` sends `invdata` on `i`, gags the block, and
re-renders it grouped. Its own regex reads four of the eight fields
(`InventorySerials.parseRow`). The state model sees every line first
(S0b item 1: state before triggers and plugins), so it already sees the
blocks Inventory Serials gags.

## 3. Options

**(A) Items, kept current — recommended.**
- Hold each item's row by objectid, from block rows and `{invitem}`.
- Hold where each item is: the carried list, the worn slots, each listed
  bag's contents.
- A full list replaces its listing. `{invmon}` moves items between listings
  by §2.2's table.
- This is the ratified scope as written.

**(B) Full lists only, no `{invmon}`.** Simpler, but stale between lists, and
226 of the 570 sessions never get a carried list. It also drops "kept
current from `{invmon}`", which is ratified. Rejected.

**(C) The model asks for lists itself** (sends `invdata` after a gap, as
dinv does). This contradicts D-123 and D-129 ("S0b listens"). Rejected;
#87 owns asking.

## 4. Questions

**Q1 — Add `{invitem}` as a feed?** #84 doesn't name it, but without it a
gained item is an objectid with no name until the next list, and in-place
changes (`keep`) are never seen. It's the same row shape, it arrives in 365
sessions, and dinv relies on it.
(a) **Add it,** as a tag-line feed beside `{invmon}`: recommended.
(b) Leave it out. Gained items stay unnamed until a list.

**Q2 — Invisible items a full list leaves out.**
(a) **The list wins:** a full list replaces the listing, so a known `I` item
leaves until the next list or `{invmon}` shows it. That's faithful to what
the game says you can see now, and Inventory Serials keeps rendering exactly
the list the game sent: recommended.
(b) Keep known `I` items the list leaves out, marked "not listed". More
complete, but it guesses why they're missing (§2.3), and a consumer must
then tell listed items from kept ones.
Can you confirm the cause: does `invdata` hide invisible items while you
lack detect invisible?

**Q3 — The vault (`{invmon}` 9 and 10).** No recording has either. By dinv's
names, 9 takes an item out of your inventory and 10 puts one in, as the
keyring's 11 and 12 do.
(a) **Handle them that way and say so: structural only, no observed
instances**: recommended.
(b) You `vault put` and `vault get` once with a recording running, and I
confirm before writing it.

**Q4 — How Inventory Serials consumes the model.**
(a) **It keeps its command, its capture and its gag,** so it still renders
only the lists it asked for. At the closing marker it renders from the
model's carried list, which that same block has just replaced. The row
parse leaves the plugin, and `keyring list` and `vault list` use the shared
parser: recommended.
(b) It only shares the row parser. Less change, but it doesn't read the
model, which D-129 asks of a promoted consumer.

**Q5 — How often the State inspector hears item changes.** A fresh login
sends ~29 `{invmon}` lines at once, and a `quaff` loop one per potion.
(a) **At most once a second, like vitals and combat** (item 3's
`liveRefresh`); plugins still hear every change: recommended.
(b) Every change.

## 5. What changes (with the recommended answers)

**MudCore, `Semantic/State/`:**
- `ItemRow` (new): the eight-field row parser, one pass over the bytes. Two
  fields from the left, five from the right, and the name between, since
  names never contain commas (§2.1). Leading whitespace is allowed, for
  keyring and vault rows.
- `Items.swift` (new):
  - `Item`: objectid, flags (the letters as sent, plus a typed view), name
    as sent and stripped, level, type, unique, wear slot, timer.
  - `ItemType`: the number, plus the names from the feeds doc; 23 has none.
  - `WearSlot`: the number, plus dinv's names.
  - `InvmonLine`: the action, objectid, container and slot, parsed from the
    bytes.
- `ActionableState+Items.swift` (new):
  - Stored: rows by objectid; the carried listing, the worn slots and the
    bag listings. Each listing is either complete since a list, or partial,
    holding what `{invmon}` has named.
  - Views:
    - `items.carried` and `items.worn`: `nil` until anything is known;
      otherwise the entries plus whether the listing is complete and when.
    - `contents(of:)`: a bag's contents.
    - `containers`: carried items of type 11.
    - `portals`: items of type 20, each with where it is.
  - An entry whose row isn't known yet is still there, by objectid.
- `ActionableStateTracker+Items.swift` (new):
  - `{invdata}`, `{invdata <bag>}` and `{eqdata}` blocks replace their
    listing.
  - `{invitem}` updates a row.
  - `{invmon}` moves an item by §2.2's table. An item that leaves inventory
    (3, 7, 9, 11) takes a listed bag's contents with it, as dinv does.
- `ActionableState.Feed` gains `.invitem` (a tag line), and `Entity` gains
  `.items`. `.items` joins `liveEntities` (Q5).

**Inventory Serials:**
- `InventorySerialsPlugin` implements `onStateChange` and keeps the carried
  entries it is handed.
- At its closing marker it renders those instead of its buffered lines;
  keyring and vault stay on their buffers.
- `InventorySerials.Item`, `parseRow` and the regex give way to `ItemRow`.
  `group` and `render` stay, with the same output.

**MudUI:**
- `StateInspectorView+Items.swift` (new): an Items section. It shows carried
  (count, complete or partial, since when), worn by slot, the listed bags
  with their counts, and the portals.
- The feeds table gains the `{invitem}` row.

**Tests and replay:**
- `ItemRowTests`, `ItemsTests`: rows, every `{invmon}` action, bag
  removal, invisible items left out by a list, and an unnamed entry named
  later. Fixtures are copied from the recordings each test names.
- `InventorySerials` tests keep their expected output.
- Corpus replay (`CorpusReplay+Items.swift`):
  - The state pin gains an `items` section: lists by kind, `{invmon}` by
    action, and agree or disagree counts at each list, as in §2.3.
  - Invariant: for every carried list in the corpus, Inventory Serials'
    render from the model equals its render from the block's own lines.

**Docs:** `docs/STATE_MODEL.md` gains Items. The feeds doc's item section
gains the `{invmon}` table, `{invitem}`, type 23 and the invisible-item
finding.

## 6. What does not change

- **Nothing is sent.** No command, no feed switched on (D-123). Whether
  `{invmon}` is on stays your setting.
- **Inventory Serials looks and behaves the same:** the same commands, the
  same gag, the same grouped lines, the same keyring and vault lists.
- **dinv is untouched.** It keeps its own Lua parse and its own database.
- **No new events.** S0a's `{invmon}` events are unchanged; the model keeps
  state from the same lines without re-classifying them.
- **What lines show or hide** is unchanged.
- **Keyring and vault contents** are not modelled.

## 7. Impact

- **Behaviour:** none visible beyond the State inspector, if Inventory
  Serials' output stays identical. The replay invariant checks that over
  every recorded carried list.
- **Risk:** Inventory Serials is a shipped feature. If the model's carried
  list ever differed from the block (Q2 (b) would make it differ), its
  output would change. Q2 (a) avoids that by construction.
- **Size:** about the size of item 2. Rows and listings are pure value
  types, and the tracker work is a dictionary update per line.

## 8. Measurement plan (per line, before any code)

`{invmon}` and `{invitem}` are per-line tag lines: about 1,200 and 280 per
session. They come in bursts on loot (an `{invitem}` and `{invmon}` per item
taken), on `quaff` loops, and at login. Following item 3:

- **Control:** a same-day Release build of `243e998c`; never Debug against
  Release.
- **B6 (per line, all lines)** and **B6b (per tag line)** on the bench
  session, alternating control and change, three runs each. Threshold as for
  item 3: **+20 ns per line** in B6. Tag lines are a small share, so the
  cost per `{invmon}` line shows in B6b.
- **Per event:** the change's cost per `{invitem}` + `{invmon}` pair,
  normalised per kill (loot lines per kill from the bench session). These
  come in the near-kill burst (the ~7–9 lines after a kill, per CLAUDE.md),
  which is where a regression would show.
- **B8 (new, per block):** replace a 535-row bag listing and a 387-row
  carried listing, timed per block. Blocks are rare, so this guards
  against a pathological cost, not a per-line one.
- **Trap check:** nothing moves ahead of the tracker's first-byte guard, and
  no new actor hop.
