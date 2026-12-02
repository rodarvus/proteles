# S0b item 5 — spells, skills and cooldowns

> **Status: approved 2026-12-02 with the recommended answers (Q1–Q5 (a)).**
> Tracking: **#84**.
> Scope: D-121, D-129, `S0B_SCOPE_PROPOSAL.md` §3 item 5.

## 1. The ratified scope, verbatim

From **#84**:

> 5. Spells, skills and cooldowns: the `slist` block (`{spellheaders}`) plus
> `{recon}`/`{recoff}`/`{sfail}`

From **`S0B_SCOPE_PROPOSAL.md` §3**, approved as D-129:

> 5. **Spells, skills and cooldowns.** Parse the `slist` block
>    (`{spellheaders}`: id, name, attack vs spellup, practiced %, cooldown),
>    and track `{recon}`/`{recoff}` and `{sfail}` reasons against it.

From **D-121**, the entity list: "spells and cooldowns". From **D-129**: S0b
listens and switches no feed on; the model says when a feed is absent
rather than showing empty state as truth.

### 1.1 My reading

- **The entity is your spell book and what is happening to it now:**
  - every skill and spell `slist` names: its number, name, target class
    (attack, spellup, self-only, …), practiced %, and the recovery it relies
    on;
  - which spells are on you now, and until when;
  - which recoveries (cooldowns) are running, and until when;
  - why each spell last failed.
- **"The `slist` block" means everything `slist` prints.** `help slist`
  says plain `slist` "shows the list of recoveries at the end" in a second
  block, `{recoveries}`, whose rows name each recovery and its seconds left.
  `{recon}`/`{recoff}` give recovery *numbers* only, so without that block
  a cooldown has no name. I read `{recoveries}` as part of the ratified
  block, not an addition. Please confirm.
- **`{affon}`/`{affoff}` belong here.** The scope names `{recon}`,
  `{recoff}` and `{sfail}`, not them, but "what is currently active" is the
  `slist` duration column, and those two tags are what keep it current
  between lists, as `{invmon}` does for items. Without them the duration
  column is stale by the next cast. I read them as in scope by the same
  "kept current" logic; that is **Q1**.
- **`{skillgain}` is not named,** and it only keeps practiced % current.
  That is **Q2**.
- **No promoted consumer exists.** Nothing in Proteles parses `slist`
  today; S0a only turns the spellup tags into events. Per D-129 (1), an
  entity with no private consumer is covered by replay validation and the
  State inspector.

## 2. What the recordings say (587 sessions, to 2026-12-01)

### 2.1 The feeds

| Feed | Lines | Sessions | Notes |
|---|---|---|---|
| `{spellheaders <label>}` full list | 603 blocks | 570 | always 619 rows: the whole skill table, learned or not |
| `{spellheaders learned}` | 5,844 blocks | 192 | 10–430 rows; never a 0% row |
| `{recoveries <label>}` | 604 blocks | 570 | 57 rows; follows every full list |
| `{affon}` / `{affoff}` | 198,882 / 198,462 | | `spell,seconds` / `spell` |
| `{recon}` / `{recoff}` | 973 / 973 | | `recovery,seconds` / `recovery` |
| `{sfail}` | 21,622 | | `spell,target,reason,recovery` |
| `{skillgain}` | 18,644 | | `spell,percent` |

- **The marker's word is a filter or a label.** `help slist` documents
  three filters: `learned`, `affected`, `recoveries`. Any other word is
  echoed into the marker as a label. Plugins sent `slist hsp` 601 times
  (at login) and `slist learned` 5,845 times (in 192 sessions); every full
  list in the corpus, labelled or bare, carries all 619 rows. No recording
  has `slist affected` or `slist recoveries`.
- **The grammar holds everywhere.** Every row inside 6,447 `{spellheaders}`
  and 604 `{recoveries}` blocks parses: `SN,Name,target,duration,Pct,
  recovery,type` and `recovery,Name,seconds`. No name contains a comma, and
  no block is left open.
- **One false block:** reading `help slist` sends its example `{recoveries}`
  block, rows and `...` lines between them
  (`session-20260822-141044`, 14:27:37). Real lists never contain a non-row
  line, so a block with one is not a list.
- **Every `{affon}` id is in the 619-row table.** Durations run 10 s to
  27,000 s. `{recon}` ids are mostly 50 (768) and 2 (199).
- **`{sfail}` reasons:** 1 lost concentration 6,960 · 2 already affected
  3,482 · 3 blocked by a recovery 1 · 4 not enough mana 7,327 · 5 nocast
  room 231 · 6 can't concentrate 3,518 · 8 don't know it 102 · 9 self-only
  on other 1. Target is self in 21,575, other in 47. No undocumented code.

### 2.2 Keeping current: do the tags agree with the next list?

The simulation keeps affects from `{affon}`/`{affoff}` and running
recoveries from `{recon}`/`{recoff}`, then compares them with each next
list in the same session. A `learned` list can only speak for the spells it
lists (a potion's or another player's spell you never learned has no row),
so affects are compared over the spells the list covers.

| | Agree | Disagree | First list |
|---|---|---|---|
| Affects, vs the next `{spellheaders}` durations | 5,865 | 11 | 571 |
| Running recoveries, vs the next `{recoveries}` | 34 | 0 | 570 |

- **Expiry times agree too.** For spells held both ways, the time `{affon}`
  gave and the time the list gives differ by 0.5 s at the median, 3 s at
  p99, 29 s at most.
- **The 11 disagreements involve 12 spells.** In 11 the list shows a spell
  on you that no `{affon}` announced (battlefaith, a skill, 4 times; bless
  twice); in 1 the model held mental barrier and the list didn't. `help spelltags`
  warns exactly of this: "there will be 'special cases' where the correct
  tags are not reported". The list puts the model right each time.
- **Practiced %:** where a `{skillgain}` changed a spell's percentage, the
  next list confirms it 13,262 times and differs 266 times. Lists replace
  the percentage either way.

### 2.3 Rate

In the bench session (`session-20260925-060200`, 1,547 kills): 2,196
`{affon}`, 2,196 `{affoff}`, 238 `{sfail}`, 115 each of `{recon}` and
`{recoff}`, 20 `{skillgain}`, one full list. Of these 4,880 lines, 104 fall
within 12 lines after a kill: **0.07 per kill**, against ~0.9 for items.
Spell tags come in bursts when a spellup plugin recasts, not at kills.

## 3. Options

**(A) The spell book, kept current — recommended.**
- Hold the book's rows by spell number, from `{spellheaders}` lists.
- Hold affects and running recoveries, seeded from lists and kept current
  from the tags.
- Hold each spell's last failure from `{sfail}`.
- This is the ratified scope with my reading (§1.1).

**(B) The book only, from lists.** Simplest, but "what is on you" and "what
is cooling down" go stale on the next cast, and `{recon}`/`{recoff}`/
`{sfail}` are ratified. Rejected.

**(C) The model asks for `slist affected` on reconnect,** as `help
spelltags` suggests to scripts. This contradicts D-123 and D-129 ("S0b
listens"). Rejected; #87 owns asking.

## 4. Questions

**Q1 — `{affon}`/`{affoff}` keep affects current?**
(a) **Yes:** affects come from lists and are kept current by these two
tags, which agree with the next list 5,865 times in 5,876. Recommended.
(b) Affects come from lists only; the tags stay S0a events alone.

**Q2 — `{skillgain}` keeps practiced % current?** #84 doesn't name it, and
practiced % changes slowly; but without it the book's percentages are as
old as the last list.
(a) **Add it,** as a tag line updating one row's percentage: recommended.
(b) Leave it out. Percentages change only with a list.

**Q3 — What a `{sfail}` leaves behind.**
(a) **Each spell's last failure** (reason, self or other, recovery, when),
replaced by its next failure and never cleared: recommended. A successful
attack cast sends no tag, so there is nothing reliable to clear on; a
consumer judges by the time.
(b) The last failure per spell, cleared when that spell's `{affon}`
arrives. That only works for spellups.
(c) Only the most recent failure, whatever the spell.

**Q4 — A `learned` list and the book.** A learned list names only what you
have practiced.
(a) **A full list replaces the whole book. A learned list updates the rows
it names, and marks every other known row 0%;** before any full list, the
book holds only learned rows and says so. Affects are replaced only for
the spells the list covers. Recommended.
(b) Only full lists replace anything; learned lists are ignored. Simpler,
but 192 sessions get learned lists and only 570 a full one at login.

**Q5 — How often the State inspector hears spell changes.** A spellup run
sends an `{affon}` per spell in a few seconds.
(a) **At most once a second, like vitals, combat and items;** plugins hear
every change: recommended.
(b) Every change.

## 5. What changes (with the recommended answers)

**MudCore, `Semantic/State/`:**
- `SpellRow.swift` (new): the seven-field `slist` row and the three-field
  recovery row, each parsed in one pass over the bytes. Names never
  contain commas (§2.1), so the name lies between the first comma and the
  fifth from the right.
- `Spells.swift` (new):
  - `Spell`: number, name, target (`SpellTarget`: the number plus the help's
    names: special, attack, spellup, self-only, object, other), practiced %,
    recovery number or `nil`, spell or skill.
  - `Affect`: spell number and when it ends (the line's time plus its
    seconds).
  - `Recovery`: number, name if a list named it, and when it ends if
    running.
  - `CastFailure`: reason (`CastFailureReason`, typed from S0a's table, code
    7 and unknown codes kept as numbers), self or other, recovery, when.
  - `Spells`: the book (`complete` since a full list, `learned only`, or
    unknown), affects and recoveries (each complete since a list, or
    partial: only what tags have named), and failures by spell. Views:
    `spell(_:)`, `attacks`, `spellups`, `affects` with names, running
    `recoveries`.
- `ActionableStateTracker+Spells.swift` (new):
  - `{spellheaders}` and `{recoveries}` blocks replace per Q4; a block with
    a non-row line is not a list (§2.1).
  - `{affon}`/`{affoff}`, `{recon}`/`{recoff}`, `{sfail}`, `{skillgain}`
    update by §2.2.
- `ActionableState.Feed` gains `.recoveries` (a tag block) and `.affon`,
  `.affoff`, `.recon`, `.recoff`, `.sfail`, `.skillgain` (tag lines).
  `Entity` gains `.spells`, which joins `liveEntities` (Q5).

**MudUI:**
- `StateInspectorView+Spells.swift` (new): a Spells section. It shows:
  - the book: spells and skills known, how many learned, complete or
    learned-only, listed when;
  - affects by name, each with its end time;
  - running recoveries by name, each with its end time;
  - recent failures by spell, with the reason.
- The feeds table gains the new rows.

**Tests and replay:**
- `SpellRowTests` and `SpellsTests`: rows, both lists, every tag, a learned
  list after a full one, the help-text block, and a tag before any list.
  Fixtures are copied from the recordings each test names.
- Corpus replay (`CorpusReplay+Spells.swift`): the state pin gains a
  `spells` section (lists by kind, tags by name, and §2.2's agree, disagree
  and first counts at each list). Invariant: every row of every list
  parses, and every block with a non-row line is the help text.

**Docs:** `docs/STATE_MODEL.md` gains Spells. The feeds doc gains
`{recoveries}`, the filter-or-label rule, the help-text false block, and
§2.2's findings.

## 6. What does not change

- **Nothing is sent.** No `slist`, no tag switched on (D-123). Whether
  SPELLUPS is on stays your setting.
- **No new events.** S0a's `affect_on`, `recovery_on`, `cast_failed` and
  `skill_gain` events are unchanged; the model keeps state from the same
  lines without re-classifying them. Events don't gain spell names.
- **Spellup plugins are untouched.** They keep their own `slist` parse; the
  model only listens.
- **What lines show or hide** is unchanged.
- **The model doesn't tick.** It stores when an affect or recovery ends; a
  consumer computes time left. Entries leave on `{affoff}`/`{recoff}` or a
  list, not when their time passes.

## 7. Impact

- **Behaviour:** none visible beyond the State inspector.
- **Risk:** low. No shipped feature changes, and nothing consumes the model
  yet but the inspector.
- **Size:** smaller than item 4. One row shape and one list kind fewer, and
  no consumer to keep identical.

## 8. Measurement plan (per line, before any code)

The spell tags are per-line tag lines, about 750 per session on average, at 0.07 per
kill (§2.3). Following items 3 and 4:

- **Control:** a same-day Release build of `5d81c9f7`; never Debug against
  Release.
- **B6 (per line, all lines)** and **B6b (per tag line)** on the bench
  session, alternating control and change, three runs each. Threshold:
  **+20 ns per line** in B6.
- **Per event:** the change's cost per spell tag, normalised per kill (0.07
  per kill), and per spellup burst.
- **B9 (new, per block):** replace a 619-row full list followed by its
  57-row `{recoveries}`, and a 430-row learned list, timed per block.
- **Trap check:** nothing moves ahead of the tracker's first-byte guard, and
  no new actor hop.
