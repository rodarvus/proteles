# S0b item 7 — floor items

Status: **approved 2026-12-04** (model only; saved names covered by tests, no
inspector field). Built; live test pending.

## 1. The ratified scope, verbatim

D-129 (3): "floor items (opening with a recordings study, since keyword
derivation for objects is unverified)". And: "Each item gets its own proposal
before code, and any item that parses per-line feeds carries a measurement plan".

#84, item 7: "Floor items: `{roomobjs}`, opening with a recordings study of
keyword derivation (`LENS_DESIGN.md` §6 open item 1)".

`S0B_SCOPE_PROPOSAL.md` item 7: "`{roomobjs}` is prose with no objectid.
`LENS_DESIGN` §6 open item 1 says whether `ConsiderKeyword`'s keyword heuristic
works for objects is **unverified**. This item therefore opens with a recordings
study, and its design waits on the result."

`LENS_DESIGN.md` §6 open item 1: "`get key` works by keyword, so a derivation like
`ConsiderKeyword`'s is the likely answer — but whether the mob heuristic
transfers to objects is **unverified**. Do not assume it; check against
recordings before designing."

### 1.1 My reading

The item has two parts: a study that answers §6 open item 1, and then a model of
what lies on the floor. The model has the shape the study allows.

### 1.2 The journey it serves (agreed 2026-12-04)

The player taps an item on the floor and picks an action in a dialog: get,
examine, sacrifice, or for a corpse, loot. Without the item's real keyword, the
lens tries the **best candidate** first. If that fails, it shows the **other
candidates** as buttons, then a **custom** field, and the player's choice is
**saved** for the next time.

Item 7 builds **only the model** for that journey:
- each floor item's ordered candidates;
- the `corpse` keyword;
- the saved-names store.

The try, then buttons, then custom flow belongs to the lens, and so does telling
a miss from a refusal or a success. Neither is built here.

## 2. The study (603 sessions, to 2026-12-03)

### 2.1 What the feed gives

- `{roomobjs}` appears in 300 sessions: 543,143 blocks, of which 487,408 are
  empty.
- It carries 87,741 item lines, 5,635 of them distinct.
- Each line is the item's **long (room) description**, with no short name and no
  objectid. Before the description it can carry:
  - an optional count prefix, `( 2)`, on 6,417 lines;
  - a run of flag letters. Observed: `M` 51,693, `I` 11,416, `H` 9,445,
    `G` 7,955, `N` 5,719, `C` 1,175, `K` 1. These are the same letters as
    `Item.Flag`, in the short form only.
- Some parenthesised words are part of the item's name, not flags. They are
  `(Polished)`, `(Enhanced)`, `(Burnished)`, `(Shiny)`, `(Sparkling)`,
  `(Gleaming)`, `(Vibrant)` and `(Dazzling)`, together 1,167 lines. For example,
  the short name `(Polished) a silver cord` lies as `(Polished) Your life's cord…`.
- Corpses make up 9,041 lines (about 10%). Their shape is
  `The [adjective] corpse of <mob> <tail>.`, with varying adjectives
  (`suffocated`, `charred`, `frazzled`, `perforated`, …) and varying tails
  (`is lying here`, `lies here`, `is here decaying`).
- Neither the reference client package nor any plugin in the repo parses
  `{roomobjs}`.

### 2.2 Ground truth

**Joined pickups.** I took every floor `get <word>` that was followed by
`{invitem}<id>,…`. Each pickup gives the item's short name and objectid. I then
joined that objectid to a dinv identify block (`| Keywords : …`; 1,246 objectids
have keywords in the corpus). That join gives the **builder's real keyword list**
for the item.

- 73 pickups.
- 35 of them have keywords.
- 12 are unambiguous: one item line in the room, one item picked up.
- 2 of those 12 are mis-joins, where the item came from somewhere other than the
  floor. That leaves **10 clean pairs**.

**Successful floor gets.** I also took the 34 successful floor gets that have a
`{roomobjs}` list for the same room. For each, the word the player typed is a
keyword that worked.

### 2.3 Results

**The mob heuristic does not transfer.** Applied to the long description,
`ConsiderKeyword`'s rule takes the first and last words, prefix 5. It hits
**0 of 10**. A mob's rule works on a *name*, and `{roomobjs}` gives a sentence
(`A small stone lies here emanating a sense of mystique.` → `small`/`mysti`).

| Candidate derivation | Clean pairs (10) |
|---|---|
| Mob rule on the long description | 0 |
| Head noun before the verb (`lies`, `is`, `rests`, …) | 7 |
| *Some* word of the long description is a keyword | 10 |
| Mob rule on the **short** name (not available from the feed) | 8 |
| Some word of the short name is a keyword | 10 |

Across the 34 successful gets, the typed word appears in a long description in
27 cases. The head-noun guess matches it in only 10.

The failures are not exotic:

| What the player typed | The long description |
|---|---|
| `get bough` | `A bough of the great forest heart lies here.` (head noun: `heart`) |
| `get trap` | `A strange contraption lies here.` (short name: `a piece of a broken trap`) |
| `get sand` | `A speckle of gold shines out at you from the ground.` |
| `get potion` | `This glass vial is half-full of a bluish liquid.` |
| `get strings` | `These sinuous strands come directly from the undead.` |

The reverse also happens. `get large` failed against
`A large iron key rests on the ground here.`, because keywords are a builder's
list and not the words of the description.

**Corpses.** `corpse` is the obvious keyword, but the corpus cannot confirm it.
There are **zero** player commands naming a corpse in 603 sessions (looting and
sacrificing are presumably automatic), and only two
`You get … from the corpse of` lines.


Since then you have confirmed in game (2026-12-04) that `corpse` is **always** a
valid keyword for a corpse, an NPC's or a player's.

### 2.4 Further facts from the recordings (2026-12-04)

These shape the model's fields. The lens will rely on them later.

- **The floor list is not re-sent after an action.** Of 89 successful `get` and
  `sacrifice` commands, none was followed by a `{roomobjs}` before the next
  command. The model therefore goes stale after the player acts. Whether the
  lens removes the item or sends a `look` is the lens's decision.
- **A miss reads differently per command.** `get` gives `You did not find that.`
  (10 instances). `examine` gives `You don't see that here.` (4). A `sacrifice`
  miss isn't recorded.
- **Refusals aren't recorded**: can't take it, too heavy, too many items, not an
  acceptable sacrifice. Their text is unknown.
- **`examine` also matches mobs** (`exa guard`), so its success alone doesn't
  prove a floor keyword.
- **Partial words work** (`get bo` → Bough; `exa dwa`), so a full word is always
  a safe candidate.

### 2.5 Verdict on §6 open item 1

The mob rule does not transfer (0 of 10). No single derived word is reliable: the
best rule, the head noun, was right 7 of 10 times on the clean pairs and 10 of 34
on real gets. But **some** word of the long description was a keyword on every
clean pair (10 of 10), and the typed word appeared in the long description in 27
of 34 real gets. An **ordered candidate list**, with the player's choice saved,
therefore suits the journey in §1.2. A single derived keyword does not.

## 3. Design

### 3.1 Parsing a floor line

The parse takes, in order:
1. the optional count prefix `( n)`, defaulting to 1;
2. the leading groups that are single `Item.Flag` letters.

The first group that is not a flag (`(Polished)`) ends the run and stays in the
description. Only the short flag form is observed; the long form is
structural only.

### 3.2 Candidates

Each item gets an ordered list of lowercase words: the best guess first, each
word once.

- **Cleanup:**
  - split on anything but letters and digits, so `..Golden.Grain.of.Sand..`,
    `->) Lunar Shadows (<-` and `luke-warm` all yield words;
  - drop a trailing `'s`;
  - drop stop words (the `ConsiderKeyword` set);
  - drop verbs and fillers (`lies`, `is`, `here`, `ground`, …).
- **Order (first draft):** take the subject phrase, meaning the words before the
  first verb. Rank its noun first, then the words on both sides of an `of` (frond
  of **kelp**, **bough** of the great…), then the rest of the subject right to
  left, then the remaining words.
- **Tuned against the corpus:**
  - the 10 clean pairs and 34 real gets from §2 become a test fixture;
  - the order is adjusted until the known keyword ranks as high as it can;
  - the proposal's handover reports "known keyword at rank 1 / in top 3 /
    present at all".
  - No rule can reach the cases where the keyword isn't in the description
    (`trap`, `potion`, `sand`). Those are what the custom name is for.
- **Corpses:** a corpse line, `The [adjective] corpse of … .`, gets `corpse` as
  its only candidate.

### 3.3 Ambiguity

Each item carries `isAmbiguous`: true when its first candidate is also a
candidate of a different floor line. Stacked copies (`( 2)`) are the same line,
so they don't count.

This is §2.4's wrong-item case, where `get key` in a room with two keys takes
whichever the game matches. The model only reports it. What the lens does about
it (go straight to the buttons, say) is the lens's call.

### 3.4 The saved names

`FloorKeywordBook` mirrors `MobKeywordBook`. Resolution, first hit wins:
1. **the player's name**, from a new `FloorKeywordOverrideStore`: one table in
   `Databases/FloorKeywords.db`, keyed by area and the lowercased description,
   like `MobKeywordOverrideStore`;
2. **`corpse`**, for corpse lines;
3. **the candidates.**

Each resolved keyword carries its source (`player`, `corpse`, `guess`), so a
surface can show a guess differently. The book exposes a setter and a clearer for
the player's name. That is what the lens's custom field (and later, a
remembered successful candidate) will call. Nothing in item 7 writes to the book
except tests.

**Key choice.** The key is area plus description, as for mobs, because the same
description can be a different item elsewhere. Items players drop travel between
areas, so their saved name won't follow them. I'm accepting that for now.

### 3.5 Rejected

- **A single derived keyword:** §2.5.
- **Learning from pickups** (`{invitem}` short name, identify keywords): a second
  source for the book, but it needs the outcome recognition this item leaves to
  the lens. It goes in an issue rather than being built here.
- **Numbered (`2.key`) or two-word (`get 'dusty key'`) handles:** their behaviour
  is unverified (§4).

## 4. Open facts to check in game (the lens needs them; item 7 doesn't)

1. Does `get 'dusty key'` (two words) match an item?
2. Does `2.key` count in the order of the floor list?
3. What do the refusals say: `get` on a sign or fountain, a `sacrifice` that
   isn't accepted, too heavy?
4. Does `exa key` prefer a key you carry over one on the floor?

## 5. What changes

- **`FloorItems.swift` (new):**
  - `FloorItems { items: [FloorItem]?, since: Date }`;
  - `FloorItem { count, flags: [Item.Flag], description, isCorpse, candidates: [String], isAmbiguous }`;
  - the parser (§3.1).
- **`FloorKeyword.swift` (new):** candidate derivation (§3.2), a pure function.
- **`FloorKeywordBook.swift` (new):** resolution (§3.4).
- **`Persistence/FloorKeywordOverrideStore.swift` (new):** a copy of the mob
  store's shape (GRDB, one table).
- **`ActionableStateTracker+FloorItems.swift` (new):**
  - `.roomobjs` blocks go here;
  - a change is emitted only when the list differs, because heartbeat blocks
    repeat;
  - a seen empty block is `[]`, and `nil` means not seen.
- **`ActionableState`:** adds `floorItems: FloorItems?` and an entity case
  `.floorItems`.
- **Session wiring:** the book is loaded the way the mob book is loaded.
- **State inspector:** a "Floor" section showing count, flags, description,
  corpse, candidates (the first marked), the ambiguity mark and the resolved
  keyword with its source.
- **Tests:**
  - the parser over recorded lines;
  - candidates against the §2 fixture, with the rank figures;
  - the book's resolution order;
  - the store round-trip;
  - the tracker (heartbeat equality, `nil` vs `[]`);
  - a corpus-replay check with a separately written recogniser: each block's
    line count equals the model's items.
- **Docs:**
  - `docs/STATE_MODEL.md`: a Floor items section;
  - `LENS_DESIGN.md` §6 open item 1: closed, pointing here;
  - `AARDWOLF_DATA_FEEDS.md`: the observed flag letters, corpse shapes and miss
    texts.
- **An issue for the lens (#92):**
  - the try / buttons / custom flow;
  - outcome recognition;
  - the stale floor after an action;
  - learning from pickups;
  - the §4 checks.

## 6. What does not change

- No feed is switched on (D-123; #87 owns enabling). With `ROOMOBJS` off, floor
  items stay unknown (`nil`).
- No command is sent and no game output is newly parsed beyond `{roomobjs}`.
  `get` / `sacrifice` / `examine` outcomes are not recognised.
- `ConsiderKeyword`, `MobKeywordBook`, occupants, carried items and `{invitem}`
  handling are untouched.
- The per-line path: `{roomobjs}` is already collected as a block by
  `TagBlockCollector` (item 1).

## 7. Impact and measurement

- The work runs **per block, not per line**: one parse when `{/roomobjs}` closes.
  A block has 0 to a few lines, there are about 1,800 blocks per session, and
  most are empty.
- Candidates are derived inside that parse, and only when the list changed.
- Measurement, as for item 2:
  - B6 per-line A/B, Release, alternating against a same-day control at
    `aaf2e96a`;
  - B6b per-block figures for the tracker;
  - anything over +20 ns per line gets reported before handover.
- No new per-line guard call on the actor-held tracker (item 2's §9 trap).
- **What could regress:**
  - heartbeat churn, if equality is wrong;
  - the new database file, which is created on the first save, not at launch,
    as the mob store does.

## 8. Verification plan

- The four gates, plus the iOS gate (MudCore changes).
- A Release build installed for you; the binary checked with `nm` on the dSYM.
- **Only you can see:** the inspector's Floor section in a room with stacked
  items, flagged items, a corpse, two items sharing a word (ambiguity) and an
  empty floor.
- **Open question:** no surface sets a custom name until the lens exists.
  Either unit tests alone cover the book, or the inspector's Floor section gets a
  small set/clear field per item so you can exercise saving live (the mob
  override's live surface is `conw kw`). I'd keep it to tests.

## 9. Measurement (2026-12-04)

Release, `PROTELES_BENCH=1`, on the largest recording (1,254,793 lines, of which
14,408 are `{roomobjs}` blocks and 2,816 floor-list changes), alternating against a
same-day control at `aaf2e96a`.

| B6, ns per line | Control | Change |
|---|---|---|
| First build, six runs each | 1,092–1,117 (mean 1,104) | 1,119–1,143 (mean 1,129) |
| Floor routing switched off (experiment) | 1,089–1,122 | 1,115–1,128 |
| With `indirect case updateState` | 1,091–1,100 (mean 1,095) | 1,082–1,106 (mean 1,092) |

**The first build was +25 ns per line, over the +20 threshold, and the floor work
wasn't the cause.** B6b, the tracker alone, moved from 106–110 to 109–111 ns per
line (about +2). With the floor block's routing switched off, B6 was still about
+19. The cause was size: `ScriptEffect.updateState` held `ActionableState`
inline, so every `ScriptEffect` (any kind) was as large as the state: 1,265
bytes at the control, 1,329 with the two floor fields. Every effect on the line
path paid for it, and item 7 added 64 bytes to each.

Making that one case `indirect` stores the state behind a pointer: a
`ScriptEffect` is 145 bytes, and B6 is at parity with the control (−3 ns). It
changes no API. It's a layout change on the hot path outside item 7's own
files, so it's flagged for approval at handover.

B10, the floor block alone, per block (worst case: every line new):

| Block | Changed list | Repeated (heartbeat) |
|---|---|---|
| 3 lines | 20.6 µs | 1.7 µs |
| 46 lines (the largest recorded beside a floor `get`) | 379 µs | 6.5 µs |

Most recorded blocks are empty (487,408 of 543,143), and a list changes on a
move or when something lands on the floor, so the per-line average stays
within B6b's +2 ns.

## 10. Revision after the first live test (2026-12-04)

Live test, recording `session-20261204-145951`. Two first picks were wrong, and
the recording explains both:

- **`( 2) (M)(G)(H)(N) This soft touch awaits you.`** got `awaits`. An identify
  in the same recording gives its keywords as `heal manor potion camo touch`.
  `awaits` isn't one of the listed verbs, so the whole sentence counted as the
  subject and its last word won. This is common: 1,074 of 4,391 distinct
  non-corpse floor lines contain no listed verb, so they fall back to the
  sentence's last word, often scenery (`room`, `wall`, `air`).
- **`A longsword, rosewood cross hilt gleaming, lies here.`** (Lost and Found)
  got `gleaming`, the last word before `lies`. The commas mark an aside.
- Also seen: donation rooms list **short names with a level**
  (`a Welcoming Pamphlet (41)`), and the first pick was the level, `41`.

**The revised rule** (§3.2 otherwise unchanged; `FloorKeyword`):

1. **Unlisted verbs.** An `-s` word (not `-ss`, four letters or more) after a
   candidate word is a verb when followed by a pronoun, `here`/`there`, an
   article, a particle (`off`, `up`, `out`, `away`, …) or an `-ly` adverb
   (`awaits you`, `spirals here`, `waves gently`). Prepositions and `of` are
   not followers, so plurals stay nouns (`bones from`, `series of`).
2. **Asides.** Words between the first two commas before the verb are dropped
   from the subject when a candidate word comes before the first comma.
3. **Numbers** are never candidates.
4. **Adverbs.** A head word of six or more letters ending in `-ly` (not `-fly`)
   moves to the end. In the corpus about 30 head words are adverbs like these
   (`especially`, `barely`, `slowly`) and 6 are nouns (`dragonfly`, `jelly`).

| Proven descriptions (17, with the potion) | First rule | Revised |
|---|---|---|
| Keyword first | 12 | 15 |
| In the top three | 15 | 16 |
| Present at all | 16 | 16 |

Across the corpus the first pick changes on 367 of 4,391 distinct non-corpse
lines. In a random sample of 30 changes, about 19 were better (`A shield blocks
your path` → `shield`, `A sign demands your attention` → `sign`), 6 worse
(`A collection of tiny lizard bones forms a bracelet` → `bones`) and 5 no
different. The other words stay on the list for the lens's buttons.

**Measured** (Release, against the same control at `aaf2e96a`, six alternating
runs): B6 1,107.8 ns per line at the control, 1,113.5 with the change (+5.7,
within +20). B6b (the tracker alone) +3 ns. B10: 21.2 µs per changed 3-line
floor, 1.8 µs per repeated one. The Swift rule matches the prototype it was
scored with on all 5,634 distinct recorded floor lines.
