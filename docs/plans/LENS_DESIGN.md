# Lenses — the paper design

> **Status: paper design, no code.** D-120 requires that S0's taxonomy be derived
> from a named consumer rather than invented, and lenses are that consumer. This
> document works backwards from the user journeys to the entities and actions
> they need, then maps each to a **verified** feed from
> [AARDWOLF_DATA_FEEDS.md](../AARDWOLF_DATA_FEEDS.md). Which lenses actually
> ship is deliberately still open — the purpose here is to size the substrate,
> not to commit a UI.
>
> Tracking: **#84** (S0b, actionable state) and **#82** (S0a, events).

## 1. What a lens is

Not a display filter. **An interaction surface**: the goal is to let a player act
meaningfully *without typing full commands and without scrolling the main window
back*. Interaction can be touch, voice, buttons, menus or shortcuts — the lens is
the model behind them, not any one of those.

Consequences that shape everything below:

- Journeys are **verb-shaped**. "Attack a mob", not "show combat text".
- A lens therefore needs **durable entity state** — what exists *now* and what can
  be done to it — which is a different shape from S0a's ephemeral events.
- The unfiltered stream stays one gesture away and is never destroyed. Lenses are
  *views over* the scrollback, not replacements for it.

## 2. The action side is nearly free

Decomposing all five journeys, **every action reduces to sending a command
string** — `kill <keyword>`, `get <item>`, `mapper goto <id>`, `cast <spell>
<target>`, `nx`, `remove <item>`. `SessionController.send` already exists and is
the only machinery required.

There is one wrinkle worth stating early: an action needs a **handle**, not a
display name. `kill "A Champion of the Order of Light"` does not work. Producing
handles is the real work, and §4 shows it is largely already solved.

So: **the entity/state side is the whole problem.** That is why the S0 split put
it in its own phase.

## 3. Journey decomposition

Verified feed column uses AARDWOLF_DATA_FEEDS.md §4/§6. "Trapped" = parsed today
but private to one consumer.

> These tables are the 2026-08 snapshot D-121 was decided on, and stay as
> written. §8 walks the same journeys against the model S0b built.

### Navigating

| Entity | Actions | Feed | Status |
|---|---|---|---|
| Exit | walk | `{exits}`, `room.info` | available |
| Custom exit | use | Mapper DB (`Mapper+CustomExits`) | available |
| Room (arbitrary) | goto | Mapper DB → `mapper goto <id>` | available |
| Occupant (mob) | target, consider | `{roomchars}` + `ConsiderKeyword` | **trapped** in `ConsiderFeature` |
| Floor item | get, open, get-from | `{roomobjs}` | **unparsed** |
| Portal | activate | `invdata` type 20; `Mapper+Portals` | **partial** — see §4a |
| Failed move | (feedback) | `room.wrongdir` GMCP | **unhandled** |

### Quests / campaigns / global quests

| Entity | Actions | Feed | Status |
|---|---|---|---|
| Quest target | attack next, skip | S&D `targets_as_json` / `target_count` | **trapped** in Lua |
| Quest state | observe | `comm.quest` GMCP | available |
| S&D command (`go`, `nx`, `qw`, …) | invoke | — (send a string) | free |

### Combat

| Entity | Actions | Feed | Status |
|---|---|---|---|
| Current enemy | observe | `char.status.enemy` + `enemypct` | available |
| Combat state | observe | `char.status.state` (8 = fighting) | available |
| Occupant (mob) | attack, aim | `{roomchars}` + keyword | **trapped** |
| Adjacent occupant | scout, move-to | `{scan}` (direction-grouped, flagged) | **unparsed**, S&D enables it |
| Exit | flee/retreat | `{exits}` | available |
| Spell / skill | cast | `slist` (id, name, **attack vs spellup**, practiced %, cooldown) | **unused** |
| Cast failure | pick another | `{sfail}` — immune/already-up/no-mana/cooldown | **unused** |
| Cooldown | wait / pick another | `{recon}` / `{recoff}` + `slist recoveries` | **unused** |
| Vitals | observe | `char.vitals` | available |
| Combat flow | observe | **event-shaped — S0a**; verb ladder ordinal (§2 of feeds doc) | S0a |

### Inventory

| Entity | Actions | Feed | Status |
|---|---|---|---|
| Worn item | remove, switch | `eqdata` | **unparsed** |
| Carried item | wear, drop, give | `invdata` | **partial** — §4a |
| Container | list contents | `invdata <objectid>`, type 11 | **partial** — `type` discarded, §4a |
| Portal | activate | `invdata` filtered to type 20 | **partial** — `type` discarded, §4a |
| Inventory change | observe | `{invmon}` | **unparsed** |

### Comms

| Entity | Actions | Feed | Status |
|---|---|---|---|
| Channel | filter, mute | `comm.channel` + `ChatStore` | available |
| Channel message | observe | `comm.channel` | available |
| Tell | observe, reply | `comm.channel`; `TELLS` tag **off** | available (tag optional) |

## 4. The entity inventory

Twelve entities cover every journey. That is the taxonomy's real size.

| # | Entity | Handle for actions | Handle source |
|---|---|---|---|
| 1 | Exit | direction word | `{exits}` |
| 2 | Room | room id | Mapper DB |
| 3 | Occupant | **targeting keyword** | `ConsiderKeyword` (S&D `gmkw` port) |
| 4 | Floor item | item keyword | from `{roomobjs}` prose — *needs derivation* |
| 5 | Carried / worn item | **objectid** | `invdata` / `eqdata` field 1 |
| 6 | Container | objectid | `invdata` type 11 |
| 7 | Portal | objectid | `invdata` type 20 |
| 8 | Spell / skill | name (and SN) | `slist` |
| 9 | Quest target | mob name | S&D target list |
| 10 | Channel | channel name | `comm.channel` |
| 11 | Vitals | — (observe only) | `char.vitals` |
| 12 | Combat event | — (observe only) | S0a |

**Handles are mostly free.** `invdata`/`eqdata` hand back a stable `objectid` for
every item — no guessing, no keyword heuristics. Only two entities need
derivation: occupants (solved — `ConsiderKeyword`) and floor items (open, §6).

### 4a. `invdata` is already parsed — but only half of it

`InventorySerials.swift` parses `invdata` (and `keyring data` / `vault data`)
today, for the Inventory Serials display feature. It reads **the first four
fields only** — `id, flags, name, level` — and explicitly discards the remaining
four, with the comment *"then 4 more fields we ignore"*.

One of those discarded fields is **`type`** — the field that identifies
**Portal (20)** and **Container (11)**. So the portal-list and bag-contents
journeys are not blocked on writing a parser; they are blocked on an existing
parser keeping four more columns. `eqdata` (worn equipment) shares the row format
but is not parsed at all.

This is the same pattern as everywhere else in this document: the feed is
understood, the parse exists, and it is scoped to one private consumer.
Widening `InventorySerials` into a shared item model is materially less work
than the "available, unused" framing would suggest — and materially different
work from writing one.

## 5. Readiness

Ranked by *(journey value) ÷ (work to first usable surface)*.

**Tier 1 — promotion only.** The feed is parsed and proven; it needs lifting out
of a private consumer.

1. **Occupants / mob targeting** — `{roomchars}` + `ConsiderKeyword`, both inside
   `ConsiderFeature`. Feeds the combat *and* navigation *and* quest journeys.
   Must exclude `(P)` entries (never offer to attack a player) — which also side-
   steps the pretitle name hazard entirely.
2. **Vitals / combat state** — `char.vitals` + `char.status`, already parsed.
   Immune to every display setting.

**Tier 2 — parse a documented structured feed.** No heuristics, no guessing.

3. **Items: worn, carried, bags, portals** — four journeys at once, with
   objectids as handles. Cheaper than it looks: `InventorySerials` already parses
   the row format and needs four more fields kept (§4a); `eqdata` reuses the same
   row shape.
4. **Spells / skills** — one `slist` parse yields the cast surface, including
   attack-vs-spellup and practiced %. `{sfail}` then explains failures.
5. **Floor items** — `{roomobjs}` is prose; needs a keyword derivation (§6).

**Tier 3 — needs a bridge out of Lua or new handling.**

6. **Quest targets** — S&D's list is reachable only from Lua today.
7. **Adjacent rooms** — `{scan}` parse; cheap, but its journey value depends on
   whether scouting is a lens anyone wants.
8. **`room.wrongdir`** — trivial, currently dropped on the floor.

**Tier 4 — S0a territory.** Combat flow as a graphical surface: the only
genuinely event-shaped item, and the one most exposed to `damage 0–6`. Use the
52-entry verb ladder's **ordinal position** as the magnitude proxy rather than
parsing damage numbers.

## 6. Open items

1. **Floor-item handles.** *Closed by S0b item 7 (2026-12-04,
   `docs/plans/S0B_ITEM7_PROPOSAL.md`).* The mob heuristic does **not** transfer
   (0 of 10 proven keywords), and no single derived word is reliable. The model
   gives each floor item ordered keyword candidates (the first is right for 15 of
   17 proven cases), `corpse` for corpses, and the player's saved name. The lens
   tries the first, offers the rest, then a custom name that is saved (#92).
2. **Which lenses ship.** Explicitly the user's call, and deliberately deferred
   until real play informs it — plan v0.1's instinct, reasserted by D-120.
3. **Player-authored lenses.** Out of scope. Unproven that players want to author
   on a phone.

## 7. What this tells S0a and S0b

**S0b (#84) — actionable state.** Twelve entities, mostly *promotion* of feeds
that already exist. The two genuinely new parsers are `invdata`/`eqdata` and
`slist`, both of which are documented CSV and each of which unlocks several
journeys at once. No line-pattern parsing is required for any Tier 1–3 entity.

**S0a (#82) — events.** The decomposition puts far less in S0a than the original
plan implied. Of twelve entities, exactly **one** is event-shaped (combat flow).
Everything else is state. The taxonomy should therefore be sized to: combat
events, plus what the existing soundpack vocabulary already fires, plus the
*transitions* that update entities (`{affon}`/`{affoff}`, `{invmon}`,
`comm.repop`, `comm.quest`). That is a much smaller and more defensible surface
than "classify the stream", and it is exactly the guard D-120 asked for.

## 8. The journeys against the finished model

*S0b item 8 (#84, `docs/plans/S0B_ITEM8_PROPOSAL.md`), 2026-12-07.* S0b's
lens is five phases away (I6), so this paper check is the only test of the
model's *usefulness* before then. It takes each verb in §3 and asks
whether the model holds the handle that verb needs. Entity and field
names are in `docs/STATE_MODEL.md`.

Each verb gets one of four verdicts:

- **Model:** the handle is in the model.
- **Join:** both halves are in the model, and a lens links them (by name,
  say).
- **Owner:** by design, another owner holds it (D-129: the Mapper,
  `ChatStore`, S&D), and a lens asks that owner.
- **Gap:** nothing holds it; filed, not built.

A handle that appears only after a list the player or a feature asks for
(`consider`, `invdata`, `slist`) still counts as Model, because S0b
switches nothing on (D-123). Whether a fresh install sees the feeds at all
is #87.

### Navigating

| Verb | Handle | In the model | Verdict |
|---|---|---|---|
| walk an exit | direction or custom command | `exits.exits[].command` | Model |
| open a closed door | direction | `Exit.closed` (the last look) | Model |
| use a custom exit | its command | `Exit.command` with `isCustom`; the Mapper's list | Model |
| goto a neighbouring room | room id | `Exit.destination` (`.room`, or the Mapper's `.mapped` uid) | Model |
| goto any room | room id | the Mapper's database | Owner |
| target or consider a mob | targeting keyword | `occupants.named.mobs[].keyword`, once someone has considered (the Consider feature does it on room entry by default) | Model |
| get or open a floor item | keyword | `floorItems.items[].keyword`, with the other `candidates` | Model |
| get from a floor container | the container's keyword, and what is inside it | the keyword is there; `{roomobjs}` gives no item type, so the model can't tell a container is one, and its contents aren't modelled | **Gap** (§8.1, #92) |
| enter a portal on the floor | keyword | the same as any floor item: a keyword, but nothing marks it as a portal | **Gap** (§8.1, #92) |
| use a portal you carry | objectid and where it is | `items.portals` (item and location) | Model |
| told a move failed | — | `room.wrongdir` | Out of S0b: #91 |

### Quests, campaigns and global quests

| Verb | Handle | In the model | Verdict |
|---|---|---|---|
| see the quest | — | `targets.quest` (state, mob, room, area, times) | Model |
| attack the quest mob | targeting keyword | `comm.quest` names the mob only; a lens finds that name among `occupants.named` and takes its keyword | Join |
| go to the quest mob's room | room id | the quest gives a room *name* and area; S&D's `go` or the Mapper resolves it | Owner |
| attack the next campaign or GQ target | S&D's index | `targets.list.targets[].index` (`xcp <index>`) | Model |
| attack it here | targeting keyword | `targets.list.targets[].keyword`, as S&D stored it | Model |
| S&D's commands (`go`, `nx`, `qw`) | — | plain strings | Owner (S&D) |

### Combat

| Verb | Handle | In the model | Verdict |
|---|---|---|---|
| see the enemy and its health | — | `combat.enemy`, `combat.enemyPercent`, `combat.fighting` | Model |
| aim at the current enemy | targeting keyword | `char.status` names the enemy only; joined to `occupants.named` like the quest mob | Join |
| attack a mob here | targeting keyword | `occupants.named.mobs[].keyword`; never a player, never an unattackable mob | Model |
| scout the next room | — | `{scan}` | Out of S0b: #91 |
| flee or retreat | direction | `exits` | Model |
| cast a spell | name (or number) | `spells.book`; `attacks` and `spellups` split it | Model |
| cast at a mob | name and keyword | `spells` plus the occupant's keyword | Join |
| pick another after a failure | the failure's reason | `spells.failures[number]` | Model |
| wait out a recovery | the recovery's end | `spells.recoveries` | Model |
| see vitals | — | `vitals` | Model |
| see the fight happen | — | S0a's combat events, not state | S0a |

### Inventory

| Verb | Handle | In the model | Verdict |
|---|---|---|---|
| remove a worn item | objectid | `items.worn` | Model |
| switch a worn item | objectids | `items.worn` and `items.carried` | Model |
| wear or drop a carried item | objectid | `items.carried` | Model |
| give an item to a player | objectid and the player's name | the item is in the model; the player isn't, because players are counted and never named | **Gap** (§8.2, #93) |
| list a bag's contents | the bag's objectid | `items.containers`, `items.contents(of:)`, once that bag has been listed | Model |
| see items change | — | `{invmon}`, through `onStateChange` | Model |

### Comms

| Verb | Handle | In the model | Verdict |
|---|---|---|---|
| filter or mute a channel | channel name | `ChatStore` | Owner |
| see a message or a tell | — | `comm.channel` through `ChatStore` | Owner |
| reply to a tell | the sender's name | `comm.channel` names the sender | Owner |

### What the walk found

Every verb in §3 has a handle, except the two gaps below and the two
deferred feeds already in #91. Two shapes recur, and a lens should know
them:

- **The join by name.** `comm.quest` and `char.status` name a mob but
  give no keyword. The model's named occupants carry both a name and a
  keyword, so a lens matches the two, ignoring case, as `consider` and
  S&D disagree on capitals. When the mob isn't in the room or nobody has
  considered it, there's nothing to match against, and the lens falls back
  to S&D's own commands.
- **A handle known only after a list.** A mob's keyword waits for a
  `consider`, and a bag's contents wait for its `invdata`. The model never
  asks. On macOS the Consider feature already considers on room entry; a
  lens that needs a list asks for it, as an action like any other.

#### 8.1 Floor containers and portals

`{roomobjs}` is a long description with no item type, so a container or
portal on the floor looks like any other item. `get all <keyword>` and
`enter <keyword>` still work through the keyword, but the lens can't know
to offer them, and a container's contents aren't modelled (`look in` has
no tag). This belongs to the floor-item lens: recorded on #92.

#### 8.2 Players as targets

`give`, and any other verb that takes a player, has no handle. The model
counts players in the room but never names them (pretitles make
`{roomchars}` names unparseable, `AARDWOLF_DATA_FEEDS.md` §4). The likely
sources are GMCP: `group` for group members and `comm.channel` senders.
Neither is in D-121's entity list, so this is filed as its own issue (#93)
rather than widening S0b.
