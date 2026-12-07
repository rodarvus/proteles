# The actionable-state model

What exists **now** in the game, and the handle each thing is acted on by
(S0b, #84; D-121, D-129). The code is `Sources/MudCore/Semantic/State/`;
the State inspector (Tools ▸ State Inspector…) shows it live, one tab per
group of entities (Room, Character, Items, Spells, Targets), each ending
with the feeds it is built from, and a Feeds tab with all of them.

Lenses are the model's consumer from I6 on. `docs/plans/LENS_DESIGN.md` §8
walks each lens journey against the handles below.

## At a glance

One row per `ActionableState.Entity`. Each links to its section.

| Entity | View | Handle | Feeds | Verified by | Consumer |
|---|---|---|---|---|---|
| [`.occupants`](#occupants-item-2) | `occupants` | a named mob's keyword (below); a presence line has none | `{roomchars}`, `consider`, `{scan}` | `OccupantsTests`, `OccupantsEngineTests`, replay | `ConsiderFeature` |
| [`.keywords`](#keywords-item-2-q4) | `keywords`, `floorKeywords` | the targeting keyword, with its source | the player's stores, `SnDdb.db`, the guesses | `MobKeywordBookTests`, `FloorItemsTests` | `ConsiderFeature` (`conw kw`) |
| [`.room`](#room-exits-vitals-and-combat-item-3) | `room` | room number | `room.info` | `OwnedStateSessionTests`, replay | `ConsiderFeature` |
| [`.exits`](#exits) | `exits` | each exit's command; its destination room | `room.info`, `{exits}`, the Mapper | `RoomExitsTests`, `OwnedStateSessionTests`, replay | the State inspector |
| [`.vitals`](#room-exits-vitals-and-combat-item-3) | `vitals` | — | `char.vitals`, `char.maxstats` | `RoomExitsTests`, `OwnedStateSessionTests`, `VitalShortcutsTests` | `VitalShortcuts` |
| [`.combat`](#room-exits-vitals-and-combat-item-3) | `combat` | none: the enemy is a name | `char.status` | `RoomExitsTests`, replay | `ConsiderFeature` |
| [`.items`](#items-item-4) | `items` | objectid | `{invdata}`, `{eqdata}`, `{invmon}`, `{invitem}` | `ItemRowTests`, `ItemsTests`, `InventorySerialsPluginTests`, replay | Inventory Serials |
| [`.spells`](#spells-item-5) | `spells` | spell number; the name for `cast` | `{spellheaders}`, `{recoveries}`, `{affon}`/`{affoff}`, `{recon}`/`{recoff}`, `{sfail}`, `{skillgain}` | `SpellRowTests`, `SpellsTests`, replay | the State inspector |
| [`.targets`](#targets-item-6) | `targets` | quest: the mob's name; campaign/GQ: S&D's index and stored keyword | `comm.quest`, S&D's publish | `TargetsTests`, `SearchAndDestroyTargetsTests`, replay (quest) | the State inspector |
| [`.floorItems`](#floor-items-item-7) | `floorItems` | keyword, with ordered candidates | `{roomobjs}`, `FloorKeywords.db` | `FloorItemsTests`, `FloorItemsEngineTests`, replay | the State inspector; the floor-item lens (#92) |

"The State inspector" as consumer is D-129 (1): an entity with no private
consumer before S0b is verified live there, and its first real consumer is
a lens.

## The frame (item 1)

Rules every entity follows:

- **Feed absent is not empty.** An entity whose feed hasn't arrived this
  connection is *unknown* (`nil`), never an empty list. S0b switches no
  feed on (D-123; #87 owns that).
- **Reference, don't copy.** The Mapper, `GMCPState`, `ChatStore` and S&D
  keep owning their data (D-129). Where the model needs their values, the
  owner hands them in (`OwnedState`, item 3): the model keeps them as given
  and names them; it never decodes or edits them.
- **One value, no hop.** `ActionableState` is a pure value held by
  `ActionableStateTracker` inside `ScriptEngine`, fed by passes already
  running there (`process(_:)` for lines, `applyGMCP` for packets), so
  state costs no actor hop per line.
- **Reset on connect.** `connectNativePlugins()` resets the model and
  reloads the keyword books, so nothing outlives a connection except what
  its owner keeps (S&D's last list, item 6).

**How a change is heard.** Each update returns a `Change`: whether anything
shown changed, and which entities did. It rides the line's or packet's own
effects, displayed and gagged alike:

- native plugins hear every entity change through
  `NativePlugin.onStateChange(_:changed:)`;
- the UI hears any change through `.updateState`, feed status included,
  except that a change to vitals, combat, items or spells alone reaches it
  at most once a second (`liveRefresh`), and a count-only change at most
  every five seconds (`countRefresh`).

**Derived views read empty while unknown.** A view computed from a list
(`items.containers`, `items.portals`, `spells.attacks`, `spells.spellups`,
`spells.failures`) returns `[]` while its source is `nil`. To tell
"unknown" from "none", check the source (`items.carried`, `spells.book`).

**Feed status.** `ActionableState.status(of:)` gives each feed when it was
first seen and its counts (blocks, incomplete blocks, arrivals), which is
how the inspector tells "absent" from "empty".

**Replay.** The corpus replay
(`Tests/MudCoreTests/Replay/CorpusReplay+State.swift` and its siblings)
runs the production tracker over every recorded session. Each item's
section names its invariants, which are checked by recognisers written a
second time in the test, and its pinned counts. It is opt-in and skipped on
CI:

```sh
PROTELES_REPLAY=1 swift test --filter CorpusReplay
```

`PROTELES_REPLAY_PIN=1` re-pins the baselines under
`~/Documents/Proteles/Diagnostics/` (`replay-state-baseline`, beside the
event and cue baselines), and only after a reviewed change.

## Feeds

| Feed | Kind | Read by |
|---|---|---|
| `{roomchars}`, `{roomobjs}`, `{invdata}`, `{eqdata}`, `{spellheaders}`, `{recoveries}`, `{scan}` | tag block | `TagBlockCollector` |
| `{exits}`, `{invmon}`, `{invitem}`, `{affon}`, `{affoff}`, `{recon}`, `{recoff}`, `{sfail}`, `{skillgain}` | tag line | `FeedMarker` recognises it; the tracker applies it |
| `room.info`, `char.vitals`, `char.status`, `comm.quest` | GMCP | the engine's GMCP seam |
| `consider` | command output (no tags) | `ConsiderWindow`, opened by the session's `sendLine` |
| `S&D targets` | a plugin's publish | the session, from the S&D host's `.searchAndDestroyModel` |

Design and measurements: `docs/plans/S0B_ITEM1_PROPOSAL.md` (the frame),
`docs/plans/S0B_ITEM2_PROPOSAL.md` (occupants),
`docs/plans/S0B_ITEM3_PROPOSAL.md` (room, exits, vitals and combat),
`docs/plans/S0B_ITEM4_PROPOSAL.md` (items),
`docs/plans/S0B_ITEM5_PROPOSAL.md` (spells),
`docs/plans/S0B_ITEM6_PROPOSAL.md` (targets),
`docs/plans/S0B_ITEM7_PROPOSAL.md` (floor items),
`docs/plans/S0B_ITEM8_PROPOSAL.md` (this document and the journey walk).

## Occupants (item 2)

`ActionableState.occupants`. Entity: `.occupants`.

| | |
|---|---|
| **Presence** | `{roomchars}`: one line per occupant, with aura flags (`help auras`). It's the room's `look` text, so a mob appears as its *description*, not its name. |
| **Names** | Any whole-room `consider` (whoever sent it: the player, the Consider feature, S&D's smartscan fallback), or the `Right here you see:` section of `{scan}`. Bound to the `room.info` room they were taken in, and dropped on leaving it. A scan never replaces this room's consider list: consider sees noscan mobs. |
| **Handle** | The targeting keyword of each *named* mob, from `MobKeywordBook`: the player's override, then S&D's `mob_keyword_exceptions`, then the `gmkw` guess. Each keyword carries its source (`player`, `snd`, `guess`). Presence lines have no handle: only 44% of considered names appear in their room descriptions. |
| **Completeness** | Names are complete when they number as many mobs as `{roomchars}` shows. Pairing is by count, never by position. |
| **Players** | `(P)` or `(Player)`. Counted, never named, never a target. Names aren't parseable under pretitles anyway (`docs/AARDWOLF_DATA_FEEDS.md` §4). |
| **Unattackable** | Consider's lines for a mob that can't be attacked (divine protection, shopkeeper, a god's disapproval or smiting, already challenged): named, flagged, never targeted. |
| **Verified by** | Unit tests over recording fixtures (`OccupantsTests`, `OccupantsEngineTests`), and the corpus replay. The replay checks, with recognisers written separately: every `{roomchars}` block's non-player count equals the model's mobs, and every name list belongs to the room `room.info` last named. Considers are opened at the `.log`'s `SEND` times. |
| **Consumer** | `ConsiderFeature`: it adopts consider lists anyone sends, re-keys on keyword changes, clears on a room known to have no mobs, and sets overrides (`conw kw <n> [keyword]`). |

### Keywords (item 2, Q4)

`ActionableState.keywords`. Entity: `.keywords`.

| Layer | Source | Notes |
|---|---|---|
| Player | `~/Documents/Proteles/Databases/MobKeywords.db` (`MobKeywordOverrideStore`) | Proteles-owned; set with `conw kw` or the `.setMobKeyword` effect. |
| S&D | `SnDdb.db` `mob_keyword_exceptions`, read-only, on connect | S&D's seeded list plus the player's `xset kw`. |
| Guess | `ConsiderKeyword.heuristic` (S&D's `gmkw`) | First and last word, 5-letter prefixes, per-area fix-ups. |

Names match **ignoring case**: `consider` capitalises every name ("Best run
away from A deputy while you can!") while S&D stores names as written.

## Room, exits, vitals and combat (item 3)

The session passes `GMCPStateStore`'s state after each packet into
`ScriptEngine.applyGMCP`, with the Mapper's custom exits for the room on
`room.info`. `ActionableState.gmcp` is that value; the entities below are
views over it. The UI hears a change to vitals or combat alone at most once
a second; native plugins hear every one.

| Entity | View | Feed | Handle | Unknown until |
|---|---|---|---|---|
| `.room` | `room: RoomInfo?` | `room.info` | `num` (-1: a room the game won't map) | `room.info` |
| `.exits` | `exits: RoomExits?` | `room.info` + `{exits}` + the Mapper's custom exits | each exit's command | `room.info`; in an unmappable room, its `{exits}` line |
| `.vitals` | `vitals: Vitals?` | `char.vitals` + `char.maxstats` | — | `char.vitals` |
| `.combat` | `combat: Combat?` | `char.status` (state, enemy, enemy %); `fighting` is "an enemy is named", which includes being put to sleep mid-fight (state 9) | none: the enemy's name isn't a keyword | `char.status` |

### Exits

Each exit records what each source says (`listedBy`), and disagreements stay
visible rather than resolved:

| | `room.info` | `{exits}` | Mapper |
|---|---|---|---|
| Compass exits | yes, with destination; -1 is a **maze** exit (stable but unmappable, or reshuffled at reset) | yes | — |
| Closed doors | listed as ordinary exits | `(east)` | — |
| Unmappable room | none listed: "not told" | the only list | — |
| Custom exits | — | `other`, never named | the mapped commands |

**Which room a line belongs to.** `room.info` arrives ahead of the room's
text, so after a run or a mobprog transport several packets precede any
text. An `{exits}` line is applied only when its directions equal the
current room's `room.info` exits (or the room is unmappable); otherwise it
belonged to a room already left and is counted (`exitLines.forAnotherRoom`).
Over 36 recordings that never lost the current room's own line, which
follows in the same burst. A door's state is the room's last look: opening
it changes nothing until the next.

**Verified by:** `RoomExitsTests` (recorded lines),
`OwnedStateSessionTests` (the session's hand-in, through the real store and
Mapper), and the corpus replay: the model's room is always the last
`room.info`'s; applied lines match the model and set-aside lines don't fit;
fighting holds exactly when the game names an enemy (579 sessions, no
violations).

**Consumers:** `ConsiderFeature` (room and combat), `VitalShortcuts`
(vitals and note mode). Rich Exits still reads `GMCPState` and the Mapper
itself; moving it onto `exits` is a follow-up.

## Items (item 4)

`ActionableState.items`. Entity: `.items`.

Your items and where each one is: carried, worn in a slot, or inside a bag
you carry. The handle is the **objectid**, which every command that takes an
item accepts. The model sends nothing: it fills from the lists someone else
asks for (Inventory Serials on `i`, dinv's refreshes, you) and keeps them
current from the game's own `{invmon}` and `{invitem}` lines.

| View | Source | Unknown until |
|---|---|---|
| `items.carried` | `{invdata}`, then `{invmon}` | a list or an `{invmon}` that moves something to or from it |
| `items.worn` | `{eqdata}`, then `{invmon}` | the same; complete only after an `eqdata` (a reconnecting login sends no `{invmon}` for worn items) |
| `items.contents(of:)` | `{invdata <bag>}`, then `{invmon}` 6 (in), 5 (out) and the leaving actions | that bag's list or an `{invmon}` 6 into it |
| `items.containers` | carried items of type 11 | `items.carried` |
| `items.portals` | type 20 anywhere, with where it is | any listing holding one |
| `items.rows` | block rows and `{invitem}` | the item's list or its `{invitem}` |

Each listing is **complete** (`listedAt` set: started from a full list, kept
current since) or **partial** (only what `{invmon}` has named). An item whose
row isn't known yet is still listed, by objectid.

**Rules.**

- A full list replaces its listing. An item it leaves out is forgotten,
  invisible ones included: `invdata` lists only what you can see now
  (proposal §2.3, Q2).
- `{invmon}` moves an item by action (`InvmonLine.Action`, dinv's names):
  1, 4, 5, 10, 12 to carried; 2 to its slot; 6 into its bag; 3, 7, 9, 11 out
  of your inventory, taking a listed bag's contents with them. Vault actions
  (9, 10) have no recorded instances: structural only.
- `{invitem}` updates a located item's row in place (`keep`), or names the
  item the next `{invmon}` adds; the game sends one before every addition.
- Keyring and vault contents are not modelled.

The UI hears a change from `{invmon}` or `{invitem}` alone at most once a
second (a login sends ~29 `{invmon}` lines at once); a full list reaches it
at once. Native plugins hear every change.

**Verified by:** `ItemRowTests`, `ItemsTests` (recorded lines, every
action), `InventorySerialsPluginTests` (the plugin renders the model's list,
through the engine), and the corpus replay: at each list, whether the model
kept current since the last one agrees with it (pinned per session), and for
every carried list, Inventory Serials rendering the model's list equals it
rendering the block as it did before item 4.

**Consumers:** Inventory Serials: at `{/invdata}` it renders the carried
list the model has just taken from that block. Its keyring and vault lists,
and a bag's list, still render from the block's own rows (`ItemRow`).

## Spells (item 5)

`ActionableState.spells`. Entity: `.spells`.

Your spell book and what is happening to it now. The handle is the **spell
number** (`showskill`'s), which every spellup tag carries; the name is what
`cast` takes. The model sends nothing: it fills from the `slist` lists
someone else asks for (spellup plugins, you) and
keeps them current from the game's spellup and skill-gain tags (`SPELLUPS`,
`SKILLGAINS`).

| View | Source | Unknown until |
|---|---|---|
| `spells.book` | `{spellheaders}` lists, then `{skillgain}` | a list |
| `spells.attacks`, `spells.spellups` | learned book rows of target 1 or 2 | `spells.book` |
| `spells.affects` | list durations, then `{affon}`/`{affoff}` | a list or a tag |
| `spells.recoveries`, `spells.recoveryNames` | `{recoveries}`, then `{recon}`/`{recoff}` | a list or a tag |
| `spells.failures` | `{sfail}` | the spell's first failure |

The book's **coverage** is `full` (a list with no filter word, or a label
such as `hsp`: all 619 skills and spells, practiced or not) or `learned`
(only `slist learned` lists so far). Affects and recoveries are **complete**
(`listedAt` set: started from a whole list, kept current since) or
**partial** (only what the tags have named). Each holds when it ends; the
model doesn't tick, so an entry leaves on its `off` tag or a list.

**Rules.**

- A full list replaces the book and the affects. After a full list, a
  `learned` list updates the rows it names, marks every other known row 0%,
  and replaces affects
  only for the spells it lists: it can't speak for a spell you haven't
  learned (proposal Q4). Before any full list, a `learned` list *is* the
  book (coverage `learned`). `affected` and `recoveries` lists aren't read (no
  recorded instances: structural only).
- A `{recoveries}` list replaces the recoveries and their names.
- A block holding any line that isn't a row is not a list: `help slist`
  prints an example `{recoveries}` block with `...` lines in it.
- `{affon}`/`{recon}` start an affect or recovery; `{affoff}`/`{recoff}`
  end it. `{sfail}` replaces the spell's last failure, which is never
  cleared (a successful attack sends no tag). `{skillgain}` moves a known
  row's practiced percentage.

The UI hears a change from the tags alone at most once a second (a spellup
run sends an `{affon}` per spell within seconds); a list reaches it at
once. Native plugins hear every change.

**Verified by:** `SpellRowTests`, `SpellsTests` (recorded lines, every
tag, both list kinds, the help text's block), and the corpus replay: at each
list, whether the affects, running recoveries and `{skillgain}`ed
percentages the model kept current agree with it (pinned per session); a
full list leaves the book holding exactly its rows; a `{recoveries}` list
leaves exactly its names; a block with a stray line leaves spells
unchanged.

**Consumers:** none in Proteles yet: nothing parsed `slist` before item 5,
and S0a's spellup events stay as they were. The State inspector's Spells
tab is the surface (D-129 (1)).

## Targets (item 6)

`ActionableState.targets`. Entity: `.targets`.

What you are sent to kill now: D-121's "quest targets", by the activity
that sets them. The activities are independent (a quest and a campaign at
once, or a campaign and a GQ), and the game tells the client about them in
different ways:

| Activity | View | Feed | Without S&D |
|---|---|---|---|
| Quest | `targets.quest: QuestState?` | `comm.quest` GMCP | known |
| Campaign | `targets.list: TargetList?` | prose (`cp info`, `cp check`), parsed by Search-and-Destroy | unknown |
| Global quest | the same list | prose (`gq info`, `gq check`), parsed by Search-and-Destroy | unknown |

No GMCP package or tag family carries a campaign or a GQ.

**The quest.** Each `comm.quest` packet moves it between hunting, target
missing, killed, waiting and ready, following the reference package's
reading of the fields (`timer` and `time`: minutes left on the quest;
`wait`: minutes to the next one). The target (mob, room, full area name) is
kept through `killed` and `missing`. `endsAt` and `availableAt` are to the
minute. Proteles sends `request quest` at login, so the quest is known
within seconds of connecting. Its handle is the mob name; the game gives no
keyword.

**The campaign or GQ list.** Search-and-Destroy owns it: the model holds
S&D's last publish (from the `[Proteles bridge]` in its `xg_draw_window()`)
and never builds or edits a list. Each target carries S&D's index (what
`xcp <index>` takes) and the keyword S&D stored for it (`gmkw`, which
guesses with `math.random`, so the bridge publishes the stored keyword and
never derives a second one). S&D holds one list at a time: on both a
campaign and a GQ, it is the list of whichever last changed, and a GQ
ending empties it until the next `cp check`. The model mirrors that as
S&D's behaviour. Only S&D's own publish reaches the model; another
plugin's `proteles.publish` reaches the panel stream as before and nothing
else. A publish that repeats the list (S&D redraws on every `xcp`) only
moves `publishedAt`. The list survives a reconnect and a re-attach: the
session seeds the model with the host's last publish, as S&D keeps it.

Neither changes often, so targets reach the UI at once.

**Verified by:** `TargetsTests` (recorded `comm.quest` packets for every
action; S&D lists), `SearchAndDestroyTargetsTests` (the real plugin's
campaign scrape: the publish carries S&D's stored keyword across redraws;
the session feeds S&D's publish to the panel and the model and another
plugin's to the panel only; attaching seeds the model), and the corpus
replay: at each `status` packet, whether the quest the model kept agrees
with the game's answer (the target, the wait, or "ready"), pinned per
session; a `start` leaves the model hunting its target, `killed` leaves it
killed, and `comp`/`fail`/`timeout` leave no quest open. S&D's lists
aren't recorded, so the corpus can't replay them.

**Consumers:** none in Proteles yet. The S&D panel keeps its own stream
(proposal Q3): it shows S&D's UI state, which isn't a target. The State
inspector's Targets tab is the surface (D-129 (1)).

## Floor items (item 7)

`ActionableState.floorItems: FloorItems?`. Entity: `.floorItems`.
(`docs/plans/S0B_ITEM7_PROPOSAL.md`.)

| | |
|---|---|
| **Feed** | `{roomobjs}`: one line per item, as its **long (room) description**, with an optional count `( 2)` and the `Item.Flag` letters `(M)(G)(H)…`. No short name and no objectid. A name quality such as `(Polished)` is part of the description. |
| **Room** | Each block replaces the list, bound to the room `room.info` last named (it arrives first in 681 of 689 recorded cases). The heartbeat's identical blocks are recognised by their lines and change no entity (they still count in the feed's status). A seen empty block is `[]`; no block this connection is `nil`. |
| **Candidates** | No keyword is in the feed, and no single word derived from it is reliable (the mob rule found none of 10 proven keywords). Each item gets ordered **candidates** instead (`FloorKeyword`): the subject's head noun, the word before an `of`, the rest of the subject right to left, then the other words. The subject ends at a listed verb or an unlisted `-s` verb followed by a pronoun, `here`, an article or an `-ly` adverb (`This soft touch awaits you.`; the full rule, with its particles and length limits, is `FloorKeyword`'s doc); an aside between commas before the verb is skipped (`A longsword, rosewood cross hilt gleaming, lies here.`); plain numbers (a donation room's levels) are never candidates; an adverb at the head moves to the end. On the 17 descriptions whose keywords the recordings prove, the first candidate is right for 15, the top three hold 16, and one has none (`A strange contraption`, keyword `trap`). |
| **Corpses** | `The [adjectives] corpse of …`, an NPC's or a player's: the keyword is always `corpse` (confirmed in game). |
| **Handle** | The keyword from `FloorKeywordBook`: the player's saved name (`FloorKeywordOverrideStore`, `Databases/FloorKeywords.db`, keyed by area and description), then `corpse`, then the first candidate. Each carries its source (`player`, `corpse`, `guess`). `isAmbiguous` marks an item whose keyword another line's candidates could also answer to (two keys): acting on it may take the wrong item. The book is `ActionableState.floorKeywords`; changing it reports `.keywords`, and `.floorItems` too when the floor's keywords change. Nothing sets a saved name yet except tests: `ScriptEngine.setFloorKeywordOverride` waits for the lens (#92). |
| **Not here** | Acting on an item, telling a miss from a refusal, and learning from what worked are a lens's (#92). The floor isn't re-sent after a `get` or `sacrifice` (none of 89 recorded), so the list is stale until the next `look` or move. |
| **Verified by** | `FloorItemsTests` (recorded lines; the proven keywords' ranks; the book; the store; the tracker), `FloorItemsEngineTests`, and the corpus replay: each block's non-blank lines, counted separately, equal the model's items, and every list belongs to the room `room.info` last named. List changes, items, corpses, ambiguous items and items without a candidate are pinned per session. |
| **Consumer** | None yet: the floor-item lens (#92). The State inspector's Room tab shows the Floor section. |

## What S0b leaves out

| Not modelled | Why | Where |
|---|---|---|
| Adjacent-room occupants (`{scan}` beyond `Right here you see:`) and failed moves (`room.wrongdir`) | not in D-121's entity list (D-129 (2)) | #91 |
| Switching feeds on | S0b listens only (D-123) | #87 |
| Players' names | pretitles make them unparseable (`AARDWOLF_DATA_FEEDS.md` §4); players are counted, never named or targeted | #93 |
| Keyring and vault contents | not in D-121's list; Inventory Serials' `keyring list` and `vault list` read their own blocks | — |
| What is inside a floor container, and which floor items are containers or portals | `{roomobjs}` has no item type, and `look in` has no tag | #92 |
| Acting on an item and recognising the outcome | a lens's job | #92 (floor items), I6 |
