# S0b item 3 — room, exits and vitals

> **Status: approved 2026-11-30: Q1–Q4 as recommended (a, a, a, a). The
> facts in §7 are settled, and they changed how `{exits}` is bound to a room
> (§2.5).**
> Tracking: **#84**. Order of work: `S0B_SCOPE_PROPOSAL.md` §3 (D-129), item
> 3 of 8. Builds on items 1 and 2 (`S0B_ITEM1_PROPOSAL.md`,
> `S0B_ITEM2_PROPOSAL.md`).

## 1. The ratified scope, verbatim

From `S0B_SCOPE_PROPOSAL.md` §3 (D-129):

> 3. **Room, exits and vitals.** These are references, not new parses:
>    `room.info` + `{exits}` + the Mapper's custom exits, and `char.vitals` +
>    `char.status` (enemy, enemy %, fighting). The model *names* what
>    `GMCPState` and the Mapper already hold; it doesn't copy them.

From **D-129**:

> The Mapper, `GMCPState`, `ChatStore` and S&D keep owning their data; the
> model references them rather than copying. … Each item gets its own
> proposal before code, and any item that parses per-line feeds carries a
> measurement plan.

And from item 1 (§4): *"Copying GMCP into the model. Rejected by D-129 …
Item 3 decides how the model names them."*

### 1.1 Reading (confirmed 2026-11-24)

- **What it adds:** the room, its exits (custom ones included), vitals and
  combat status, each as a named entity with its handle. The data stays
  where it lives, and nothing new is parsed.
- **Why it's third:** it settles the "reference, not copy" pattern before
  item 4's parses.
- **How it's checked:** it shows in the State inspector and adds its
  sections to `docs/STATE_MODEL.md`.
- **What it leaves out:** `{scan}` and `room.wrongdir` stay in #91.

## 2. Findings

All figures are from the 30 most recent recordings (2026-11-12 to 11-24,
61.7 hours), mined with a script that reads the `.log` files.

### 2.1 Where the data lives today

| Data | Decoded by | Read by |
|---|---|---|
| `room.info`, `char.vitals`, `char.maxstats`, `char.status` | `GMCPStateStore`, an actor on the session side, once per packet | the status bar and panels (`GMCPStateModel`) |
| the same packages, again | **privately, inside native plugins**: `ConsiderFeature` (`room.info`, `char.status`), `VitalShortcuts` (vitals, maxstats, status), `TextToSpeech` (vitals, maxstats), and the state tracker itself (`room.info`'s num and zone, for occupants) | each its own plugin |
| custom exits | the `Mapper` actor (`currentRoomCustomExits()`) | Rich Exits, through a cache in `SessionController` |
| the `{exits}` line | nobody: Rich Exits uses it only as "draw the exits now" and ignores its text | — |

So `GMCPState` is **not reachable from the engine**, where the native
plugins and the state model run. Its owner is another actor, and the
plugins are synchronous value types that can't await it. A literal
reference across that boundary isn't possible. The real question (Q1) is
whose decode the engine's value comes from.

Packets per hour: `char.status` 1,595, `char.vitals` 1,581, `room.info` 940,
`char.maxstats` 88.

### 2.2 `{exits}` says things `room.info` doesn't

`{exits}[ Exits: north (east) south ]`. A direction in parentheses is a
**closed door**. I compared each `{exits}` line with the `room.info` before
it. The line arrives a median 6 ms after `room.info` (p95 20 ms, max 0.8 s),
and 29 were repeats in the same room.

| | Lines |
|---|---|
| Compared | 28,451 |
| Same set of directions | 27,812 (97.8%) |
| At least one closed door `(dir)` | 2,347 (8.2%); 2,773 closed tokens |
| **Unmappable room (`num` -1): `room.info` exits empty, the line lists them** | **249** |
| The line has an extra word **`other`**: a custom exit (§7) | 362, in a few rooms (`songpalace` 47018, `hedge` 15162/15173) |
| `room.info` has a direction the line doesn't | 19, all room 31407; the line was the room before's (§2.5) |
| Different sets | 8, all room 4509; the line was the room before's (§2.5) |
| A `room.info` exit with destination -1: a maze exit (§7) | 264 |

What follows:

- **Closed doors appear only in `{exits}`.** `room.info` lists a closed door
  as an ordinary exit.
- **In unmappable rooms, `{exits}` is the only source.** An empty
  `room.info` exit table there means "not told", not "no exits".
- **`other`, 31407 and 4509 are explained** in §2.5 and §7.

`{exits}` is on because of **your in-game setting**: Proteles sends
`tags exits on` only when Rich Exits is enabled, and none of these sessions
sent it. A new player won't have it, so the model must say when it's absent.

### 2.3 Rich Exits today, from the code

Rich Exits rebuilds the line from `room.info` and the mapper. By the code
(`RichExits.render`, `SessionController.refreshRichExits`), in an
unmappable room it has no exits to show and draws `[ Exits: none ]`, while
the game listed five. That's 249 times in these sessions. It also draws
closed doors as plain links and drops `other`.
This is **structural only**: the `.log` records what the game sent, not
what was drawn. I haven't seen it on screen.

### 2.4 `char.status`

| `state` | Packets | Meaning (data-feeds doc §5) |
|---|---|---|
| 8 | 72,372 | in combat |
| 3 | 21,867 | active |
| 12 | 4,048 | running |
| 2 | 114 | login sequence |
| 9 | 5 | sleeping |
| 11 | 4 | resting or sitting |

`enemy` and `enemypct` are both present in **every** state-8 packet and in
no other (72,372 of 72,372). So "fighting", "with whom" and "how hurt" agree
in the data. *(Corrected 2026-11-30 by the full corpus replay, 579 sessions:
four packets in two sessions name an enemy in state 9, when a mob's spell
puts you to sleep mid-fight. `fighting` therefore means "an enemy is
named", §8.)* `char.status` also carries `pos`, `hunger` and `thirst`, and
`room.info` carries `outside`, `mapterrain` and `racebonus`. We decode none
of these, and item 3 doesn't add them.

### 2.5 Which room a `{exits}` line belongs to (added 2026-11-30)

`room.info` arrives **ahead of** the room's text. When several rooms pass
before any text (a run, or a mobprog that moves you on arrival), the
packets come first and the text after. Over the 36 most recent recordings,
counting `room.info` packets since the previous `{exits}` line:

| | `{exits}` lines |
|---|---|
| One `room.info`: the line matches it | 17,157 of 17,157 |
| Several (runs, transports): the line matches the latest | 8,666 |
| Several: the line matches an **earlier** one | 75: the labyrinth and 4509 cases. Each time, the latest room's own line follows in the same burst |
| Several: none match | 14, each with an unmappable room (-1) among them |
| None since the last line (a second `look`) | 80 |

**The rule:** a `{exits}` line is taken for the latest room only when its
directions (closed doors included, `other` aside) equal that room's
`room.info` exits, or the room is unmappable (no GMCP exits to check).
Otherwise it belongs to a room already left: it is counted, not applied. In
the recordings, that never loses a line for the room you're in.

## 3. Options

### Q1 — How does the model hold what `GMCPState` and the Mapper own?

This is the D-129 question. Quoting it again: *"the model references them
rather than copying."*

- **(a) The owner hands its value in. Recommended.**
  - **The flow:** at the GMCP seam the session already awaits
    `gmcpState.apply(message)`, then `scriptEngine.applyGMCP(…)`. `apply`
    returns the store's updated `GMCPState`, and the session passes it into
    `applyGMCP`. After the mapper ingests a `room.info`, the session also
    passes that room's custom exits.
  - **The model** keeps the owners' latest values as given: read-only, and
    never decoded or edited by the model. It adds only names: the `room`,
    `exits`, `vitals` and `combat` accessors and their handles.
  - **One decoder per package:** the store stays the only one. The private
    decodes go: the tracker's, and those in `ConsiderFeature` and
    `VitalShortcuts` (Q4).
  - **Cost:** no new actor hop for GMCP, since the value rides the existing
    call. For custom exits, one `mapper` call per `room.info`, about 940 an
    hour; Rich Exits already makes it when it's on.
  - **Honest caveat:** in Swift terms the engine holds a *value*, a copy of
    the owner's latest state. What D-129 protects holds: one owner, one
    decoder, and nothing the model can drift from. If you read "rather than
    copying" more strictly, (c) is the literal reading.
- **(b) The engine decodes its own.** The store's decode becomes a pure
  `GMCPState.apply(package:json:)`, and both the store and the tracker
  call it. One decoder *implementation*, but two decodes per packet and
  two instances that can disagree. For example, `char.status` before the
  character is in game reaches the store but is held from the engine.
  Rejected: it's the copy D-129 rules out.
- **(c) Names only; the UI composes.** The model gains entity names and
  feed status, and nothing else. The inspector and future lenses read
  `GMCPStateModel` beside `ActionableStateModel`. Native plugins keep their
  private decodes, since they can't reach `GMCPState`. This is the most
  literal reading, and the cheapest, but item 3 would have no consumer
  except the inspector, and the iOS lenses would each re-assemble room,
  exits and vitals in the UI.

Either way, the replay needs the decode as a pure function. So
`GMCPStateStore`'s private `decodeModule` moves onto `GMCPState` as
`mutating func apply(package:json:) -> Bool`, and the store calls it. The
behaviour is unchanged.

### Q2 — What does `{exits}` contribute?

The scope lists `{exits}` among the sources *and* says "not new parses".

- **(a) Read its directions and closed doors. Recommended.**
  - **The parse:** one split of a line `FeedMarker` already recognises,
    once per room look (about 460 an hour).
  - **What it gives:** the only source for closed doors (8% of rooms) and
    for exits in unmappable rooms (§2.2).
  - **Disagreements are kept, not resolved:** each exit records what each
    source says, so the 31407 and 4509 cases show as disagreements rather
    than being hidden.
- **(b) "Seen in this room" only, as Rich Exits uses it.** No parse, but
  the model can't say a door is closed, or that an unmappable room has
  exits.

### Q3 — Does "vitals" include `char.maxstats`?

The scope names `char.vitals` and `char.status`.

- **(a) Yes. Recommended.** HP without its maximum isn't actionable: every
  reader of vitals (the status bar, `VitalShortcuts`, `TextToSpeech`)
  pairs it with `char.maxstats`. `GMCPState` already holds it, so under
  Q1 (a) it costs nothing.
- **(b) No,** as written. Consumers keep pairing it themselves.

### Q4 — Which consumers read the model in item 3?

- **(a) `ConsiderFeature` for room and combat, `VitalShortcuts` for
  vitals. No visible change. Recommended.**
  - **`ConsiderFeature`** drops its `room.info` and `char.status` decodes
    and reacts to `.room` and `.combat` changes instead. Its walk, combat
    and safe-room guards read the same fields. The change rides the same
    packet, in the same order: the combat end arriving before the kill line
    (item 2 §10) is unchanged.
  - **`VitalShortcuts`** reads vitals, maxima and note mode from the model.
    It keeps its own `char.base` and `group` decodes, which are outside S0b.
  - **Exits** have no engine-side consumer, so they're checked by the
    inspector and the replay, as D-129 allows.
- **(b) (a), plus Rich Exits reads exits from the model** and, with that,
  draws what the game shows: closed doors marked, exits in unmappable
  rooms, and `other` (once §7 says what it is). This is a user-visible
  change to a shipped feature, and it moves Rich Exits' cache onto the
  model's snapshot. Recommended as **its own follow-up issue**, sequenced
  right after item 3 so it gets its own live test, rather than inside it.
- **(c) Inspector only.** No consumer changes, and the private decodes
  stay.

`TextToSpeech` is unchanged either way (accessibility is deferred, D-120).

## 4. What changes under the recommendations (Q1 a, Q2 a, Q3 a, Q4 a)

**MudCore, `GMCP/`:**

- `GMCPState.apply(package:json:) -> Bool`: the store's decode, moved and
  made pure. `GMCPStateStore.apply` calls it, and returns the new state when
  something changed.

**MudCore, `Semantic/State/`:**

- **Owners' values** (set only at the seam):
  - `ActionableState.gmcp: GMCPState`: the store's latest.
  - `customExits: [RichExits.CustomExit]?`: the Mapper's, for the current
    room; `nil` until the mapper has answered for this room.
- **`ShownExits`:** the parsed `{exits}` line for the current room
  (directions, closed, `other`). It's dropped when `room.info` names
  another room, as named occupants are.
- **Named views** (computed; `nil` means unknown):
  - **`room: Room?`:** id (the handle; -1 means unmappable), name, zone,
    details.
  - **`exits: Exits?`:** one entry per direction or custom command. Each
    holds:
    - the **command** (the handle);
    - the **destination**: a room number from GMCP, or a uid from the
      mapper; `nil` when GMCP says -1, kept rather than dropped;
    - **closed**: `nil` without `{exits}`;
    - **listed by**: `room.info`, `{exits}`, the mapper.

    There's also one flag for whether `{exits}` showed `other`.
  - **`vitals: Vitals?`:** current values, and maxima when known.
  - **`combat: Combat?`:**
    - the raw `state` and its name from the data-feeds table;
    - `fighting` (state 8; revised in §8 to "an enemy is named");
    - `enemy` (colour-stripped) and `enemyPercent`.

    Combat has no targeting handle: the enemy's name isn't a keyword.
- **Entities:** `.room`, `.exits`, `.vitals`, `.combat`, each reported only
  when its view's value actually changes.
- **The tracker** reads the room from `gmcp` for binding named occupants,
  and its own `RoomKey` decode goes. `ScriptEngine.applyGMCP` takes the
  owner's state (`nil` from callers that have none, such as some tests),
  and `ingestState` takes it before the native plugins hear the packet.

**`SessionController+Inbound`:** passes the store's state and the mapper's
custom exits along the existing call. No new stored property
(`SessionController` is at 598 lines).

**Consumers:** `ConsiderFeature`, `VitalShortcuts` (Q4 a).

**The State inspector:** sections for Room, Exits (a table, with each
source's say), Vitals and Combat.

**Replay:** the state pass applies each GMCP packet to a `GMCPState` with
the same pure function, then hands it in, as the session does. Three new
invariants, each checked by a recogniser written separately:
- **Room:** the model's room is always the last `room.info`'s.
- **Exits:** every `{exits}` line's directions and closed doors equal the
  model's.
- **Combat:** `fighting` holds exactly when an enemy is named. The game
  agrees in every recorded packet (§2.4), so a break shows the game
  changed.

The exits comparison in §2.2 becomes a report in the replay output, not an
invariant.

**`docs/STATE_MODEL.md`:** sections for Room, Exits, Vitals and Combat.

## 5. What does not change

- **No feed is switched on.** `tags exits on` stays Rich Exits' (D-123).
- **The owners keep their data:** `GMCPStateStore` stays the only decoder,
  and the Mapper the only owner of custom exits. The model never writes to
  either.
- **Display and plugin effects:** Rich Exits, the status bar, gauges and
  `TextToSpeech` are unchanged, and so are the effects `ConsiderFeature`
  and `VitalShortcuts` produce.
- **Out of scope:**
  - `{scan}`, `room.wrongdir` (#91);
  - group members' vitals;
  - `pos`, `hunger`, `thirst`, `outside`, `mapterrain`, `racebonus`;
  - the mapper's door and level fields.

## 6. Impact and measurement plan

Item 3 runs per GMCP packet, and once per `{exits}` line, so this is agreed
before code:

- **B7 (new):** `ScriptEngine.applyGMCP` per packet. It replays the largest
  recording's GMCP stream with the owner's state handed in, as the session
  does. It's Release, run alternately against a same-day control at
  `25a1ecc1`, normalised per packet. Anything over +2 µs a packet gets
  reported before handover.
- **B6 / B6b:** B6 is the per-line A/B, expected unchanged. B6b's per-tag-line
  figure covers the `{exits}` parse.
- **The UI:** today a vitals packet publishes nothing once its feed is seen.
  With `.vitals` and `.combat` as entities it would publish about once a
  second in combat. Changes that touch only vitals or combat go to the
  inspector **at most once a second**. Native plugins hear every change, as
  they do today through their own decodes.
- **What gets cheaper:** per `room.info`, the engine side decodes twice
  fewer times (the tracker and `ConsiderFeature`). Per `char.status`, the
  same for `ConsiderFeature` and `VitalShortcuts`.
- **What could regress:**
  - `ConsiderFeature`'s auto-refresh timing, which its replay tests and the
    scenario replay cover;
  - `VitalShortcuts` before the first packet (it must still say it doesn't
    know vitals);
  - a GMCP packet that fails to decode, which must leave the model's value
    unchanged, as it leaves the store's.

## 7. Facts settled in game (2026-11-30)

From you, and checked against `session-20261130-075850` where they could be:

1. **`other` is a custom exit:** any command the area's builder chose for
   that room. A client with a mapper shows the mapped one; without a mapper,
   the player has to find it by hand. Your live mapper database holds
   hundreds. The model records that the game showed `other`, beside the
   Mapper's custom exits. "`other` shown, none mapped" means a custom exit
   nobody has mapped yet.
2. **Room 31407:** a mobprog in the Queen's palace (31406) sends you there,
   unless you carry the key. The recording shows it at 09:17:48: two
   `room.info` packets 3 ms apart (31406, then 31407), then both rooms'
   text in one burst. The `south` line was the palace's; the entrance's
   own `north south` followed and agrees with GMCP.
3. **Room 4509:** the same shape. The `east (west)` line matches 4508; 4509's
   own `north (east) south up down` follows in the same burst
   (`session-20261128-133046`, 13:36:07.412).
4. **A GMCP exit to -1 is a maze exit:** either a stable exit that can't be
   mapped (area `light`), or one reshuffled at each reset (`vlad`,
   `goldrush`, and many more). The model keeps it, with the destination
   named as a maze.

## 8. Implementation notes (2026-11-30)

Where the code differs in detail from §4, and why:

- **`OwnedState`** carries the hand-in: `gmcp` (the store's state after the
  packet, from `GMCPStateStore.applyReturningState`) and `customExits`
  (`Mapper.currentRoomCustomExits()`, on `room.info` only; `nil` without a
  mapper). `ScriptEngine.applyGMCP` takes it as one optional parameter.
- **Without a hand-in** (tests, the replay's older paths), the tracker
  decodes the packet with the store's own pure decoder
  (`GMCPState.apply`). The session always hands in, so in play there is
  one decode per packet.
- **Views, not copies:** `room` is `RoomInfo` itself; `vitals`, `combat` and
  `exits` are computed from `gmcp`, the Mapper's exits for the room, and the
  room's last fitting `{exits}` line. `gmcp` is public read-only for fields
  S0b doesn't name: `ConsiderFeature` reads the alignment there.
- **`{exits}` counts** (`exitLines`: applied, for a room already left,
  unreadable) publish like the arrival counts, not on every line.
- **Plugins and the UI:** an entity change always reaches native plugins.
  `.updateState` for a change to vitals or combat alone waits for
  `liveRefresh` (1 s); a pending one goes out with the next packet or line
  past it.
- **`ConsiderFeature`** handles occupants before the room within one
  `onStateChange`, the order it had when the room came through `onGMCP`.
  Its tests deliver packets through the same path (`deliver(package:json:)`).
- **Fixtures:** four test `room.info` payloads lacked `name`, which
  `RoomInfo` requires and every recorded packet has (58,016 of 58,016);
  they now carry one.
- **`fighting` is "an enemy is named"**, not "state 8". The full corpus
  replay (579 sessions, 5.9 million GMCP packets) found the game naming an
  enemy in state 9 four times: "The red mist of doom has put you to sleep!"
  mid-fight (`session-20261010-065250`, 20:40:02; and
  `session-20260902-103335`). You're still in that fight. The raw `state`
  stays on `Combat` for consumers that need it; `ConsiderFeature` reads the
  state, as before.

