# S0b item 6 — quest targets

> **Status: approved 2026-12-02 with the recommended answers (Q1–Q5 (a)).**
> Tracking: **#84**.
> Scope: D-121, D-129, `S0B_SCOPE_PROPOSAL.md` §3 item 6.

## 1. The ratified scope, verbatim

From **#84**:

> 6. Quest targets: S&D's target list bridged out of Lua, read-only (S&D
> stays the owner)

From **`S0B_SCOPE_PROPOSAL.md` §3**, approved as D-129:

> 6. **Quest targets.** Bridge S&D's target list (`targets_as_json`,
>    `target_count`) out of Lua into the model, read-only. S&D stays the
>    owner.

From **D-121**, the entity list: "quest targets". From **D-129**: S0b
listens and switches no feed on; the Mapper, `GMCPState`, `ChatStore` and
S&D keep owning their data, and the model references them rather than
copying them. `LENS_DESIGN.md` §3 lists the journeys: a quest target is
attacked or skipped ("attack next, skip"), and its handle is the mob name
(§4, entity 9).

### 1.1 My reading

D-121's "quest targets" is the generic term: the mobs you are sent to kill
by any of Aardwolf's three activities. They differ in where the game tells
you about them:

| Activity | Targets | Feed | Without S&D |
|---|---|---|---|
| **Quest** (questmaster) | one mob | `comm.quest` GMCP | known |
| **Campaign** (`cp`) | a list | prose only (`cp info`, `cp check`), parsed by S&D | unknown |
| **Global quest** (`gq`) | a list | prose only (`gq info`, `gq check`), parsed by S&D | unknown |

No GMCP package or tag family carries a campaign or a GQ. In the last 40
recordings, the only quest-shaped GMCP is `comm.quest`; `group` has a
per-member quest flag, and `comm.channel` carries GQ announcements, not
target lists. The activities are independent: you can be on a quest and a
campaign at once, or on a campaign and a GQ.

- **The entity is what you are hunting now:**
  - the quest's one target (mob, room, area, and when the quest ends), from
    GMCP;
  - the campaign or GQ list S&D builds, with each target's mob, area or
    room, and whether it is dead, unlikely or the one being hunted.
- **Its handle** is what an action needs: the target's index in S&D's list
  (`xcp <index>`, which the S&D panel already sends) and the keyword S&D
  would attack it with.
- **S&D stays the owner of campaign and GQ lists.** The model holds what S&D
  last published. It never builds or edits a target list, and Proteles
  gains no campaign or GQ parse of its own: without S&D, those targets read
  "not seen", never empty.
- **S&D holds one list at a time.** Its `current_activity` is only `cp`,
  `gq` or `none` (never `quest`; the quest lives apart, in `quest_target`).
  On both a campaign and a GQ, `main_target_list` is the list of whichever
  activity last changed, alongside `player_on_cp`/`player_on_gq`. A GQ
  ending sets the activity to `none` and empties the list even while a
  campaign is still on, until the next `cp check`. The model mirrors that
  as S&D's behaviour; it doesn't paper over it.
- **Not in scope:**
  - quest rewards and completion, which are S0a events;
  - S&D's own settings, cooldown display and version;
  - anything that sends a command.

## 2. What exists today

The scope proposal called the list "trapped in Lua". That has since
changed: the bridge already exists. It just doesn't reach the state model.

- **The `[Proteles bridge]`** (`SearchAndDestroyHost+BridgeInjection.swift`,
  #53) is injected at load into S&D's `xg_draw_window()`.
  - It publishes S&D's whole display model as JSON: activity, the target
    list, the quest, the GQ id and the next quest time.
  - The JSON goes through `proteles.publish` → `.publishModel` →
    `SessionController.publishedModels` → the S&D panel, which decodes it
    (`SearchAndDestroyModel`, `SnDPanelModel`).
- **`targets_as_json` / `target_count`** are separate. They are the
  shim-readable accessors that other plugins call through `CallPlugin`
  (`.searchAndDestroyState`), mirrored into the shim runtime.
- **Neither reaches `ActionableState`.** The tracker lives on
  `ScriptEngine`, and S&D runs on its own host actor.
- **S&D redraws, and so publishes, on activity events, not per line or per
  room.** Its 42 `xg_draw_window()` calls sit in:
  - campaign, GQ and quest changes (`cp_info_end`, `cp_mob_killed`,
    `quest_status_gmcp`, `build_main_target_list`, …);
  - `xcp`/`qw`/`ht` targeting;
  - setting changes.
- **The target list carries no keyword.** S&D computes one per target
  (`v.kw = gmkw(v.mob, v.arid)`) and per quest (`quest_target.keyword`).
  `qk`/`kk` attack with `current_target.keyword`. The bridge doesn't
  publish either.

## 3. What the recordings say (594 sessions, to 2026-12-02)

- **Campaigns and GQs: prose only.** The target list comes from the game's
  `cp check`/`gq check` output, which S&D parses. 305 sessions have a
  `cp check` list and 29 joined a GQ.
  - Publishes aren't recorded, so the corpus cannot replay S&D's list
    without running S&D.
- **The quest: GMCP.** `comm.quest` is in 588 of 594 sessions. Proteles
  asks for it at login (`request quest`). The shapes:

  | action | count | fields |
  |---|---|---|
  | `start` | 1,884 | `targ`, `room`, `area` (full name), `timer` (minutes) |
  | `status` | 2,538 | `status: ready` (1,646), `wait` (830), or the open quest as in `start` (62) |
  | `killed` | 1,722 | `time` |
  | `comp` | 1,716 | rewards, `wait` |
  | `ready` | 1,854 | — |
  | `warning` | 159 | `time` |
  | `fail` / `timeout` | 138 / 25 | `wait` |
  | `reset` | 22 | `timer` |

  S&D reads the same packets (`quest_status_gmcp`). Proteles today only
  turns them into events (S0a) and the quest-ready notification. Nothing
  holds them as state.

## 4. Questions

**Q1 — Where does the quest's target come from?** (Campaigns and GQs have
no choice: S&D is their only source.)

- **(a) `comm.quest` GMCP, read by the tracker. Recommended.**
  - It is structured, verified in 588 sessions, and works without S&D.
  - The corpus replay can check it: start → killed → comp.
  - It follows "GMCP > tags > line patterns".
- **(b) S&D's published quest.** One source for all three activities, but:
  - it only exists while S&D is installed;
  - it can't be replayed;
  - S&D derives it from the same GMCP anyway.

**Q2 — How does S&D's list reach the tracker?**

- **(a) S&D's own publish becomes its own effect. Recommended.**
  - The S&D host turns its `.publishModel(json)` into
    `.searchAndDestroyModel(json)`.
  - The session applies it twice: to `publishedModels` exactly as today
    (the panel is unchanged), and to `ScriptEngine` for the tracker.
  - A `proteles.publish` from any other plugin keeps today's path and never
    reaches the model.
  - Cost: one actor hop per S&D redraw. Redraws follow activity events,
    not lines.
- **(b) The session forwards every `.publishModel`.** Simpler, but any
  plugin that calls `proteles.publish` would be read as S&D.
- **(c) Poll `targets_as_json`.** This reuses the shim accessor, but it
  polls, and it carries less than the published model.

**Q3 — Does the S&D panel become a consumer of the model?**

- **(a) No; the panel keeps its stream. Recommended.**
  - The panel shows S&D's own UI state (cooldown, version, can-request),
    which isn't a quest target.
  - It stays S&D's view of S&D's data.
  - D-129's promotion pattern fits a feed parsed by one private consumer.
    Here the parse is S&D's own, and it stays S&D's.
- **(b) Yes.** Decode once in MudCore, and the panel reads the model. That
  means one path, but it widens the model to S&D's UI fields, or splits the
  panel across two sources.

**Q4 — The attack handle: where does a target's keyword come from?**

- **(a) Published by the bridge. Recommended.**
  - Add each target's `kw` and the quest's `keyword` (S&D's `gmkw`) to the
    bridge's JSON.
  - The model then holds exactly the keyword `qk`/`kk` would use.
  - The bridge is Proteles code, injected at load, so the submodule is not
    touched.
- **(b) Derived natively** with `ConsiderKeyword` from mob name and area.
  This needs no bridge change, but it can disagree with what S&D sends,
  for example when area keys differ (S&D maps "Outer Space" to `sohtwo`).
- **(c) No keyword; the index only.** Enough for `xcp <index>`, but the
  model would lack the handle the scope proposal names.

**Q5 — What happens to S&D's campaign or GQ list on a fresh connection?**

- **(a) Mirror S&D. Recommended.**
  - The model holds whatever S&D last published.
  - It is seeded from the host's captured model at attach and after the
    connection reset, the same way the shim's S&D state is seeded today.
  - The model and the S&D panel never disagree. S&D re-checks the campaign
    at load (`do_cp_info()` from `load_area_range_index`) and republishes.
- **(b) Reset with the connection.** The list reads "not seen" until S&D's
  next redraw.
  - That is consistent with the other feeds, but the panel would show
    targets that the model calls unknown.

The quest's `comm.quest` state resets with the connection either way.
Proteles sends `request quest` at login, so it returns within seconds.

## 5. What changes (with the recommended answers)

- **MudCore, `Semantic/State/`:**
  - `Targets`, a new entity and slot `state.targets`, with two independent
    halves named by their activities:
    - `quest: Quest?`: the quest's mob, room, area, `endsAt`, and status
      (on, killed, waiting until, ready). It is kept from `comm.quest`.
    - `list: TargetList?`: S&D's last published campaign or GQ list. It
      holds the activity it belongs to (campaign, GQ or none),
      `onCampaign`/`onGlobalQuest`, and the targets, each with index, mob,
      keyword, area or room, location, and the dead, unlikely and current
      flags.
  - Feeds:
    - `comm.quest` (GMCP);
    - `S&D targets`, a new kind for a plugin's publish. Its arrivals count
      publishes.
  - `Entity.targets`. It is not in `liveEntities`: changes are rare,
    so they reach the UI at once.
- **MudCore, the S&D host:**
  - the bridge adds `keyword` per target and for the quest (Q4);
  - `consume` emits `.searchAndDestroyModel` for its own publish (Q2).
- **MudCore, the session:**
  - applies `.searchAndDestroyModel` to the panel stream and to the
    tracker;
  - seeds the tracker from the host's captured model at attach and after
    reset (Q5).
- **MudUI:**
  - a **Targets** tab in the State inspector: the quest, then the
    campaign or GQ list, then the tab's feeds;
  - `StateInspectorTab.tab(for:)` places both feeds.
- **Docs:**
  - `docs/STATE_MODEL.md` gains a Targets section;
  - `docs/AARDWOLF_DATA_FEEDS.md` gains a note on the `comm.quest` shapes.

## 6. What does not change

- **S&D** builds, orders and edits its list exactly as today. Nothing is
  written back, and no command is sent.
- **The S&D panel** keeps reading `publishedModels`, with the same JSON
  plus one new field it ignores.
- **`targets_as_json`, `target_count` and `CallPlugin`** answer as today.
- **S0a's quest events, the quest-ready notification and the soundpack**
  are untouched.
- **Display:** nothing shown or hidden changes.

## 7. Impact

- **Per line:** nothing. Neither feed is a line.
- **Per GMCP packet:** the tracker already looks up every package in its
  feed table. Adding `comm.quest` adds one table entry and parses only
  `comm.quest` packets, about five per quest.
- **Per S&D redraw:** one JSON decode and one actor hop. Redraws come from
  activity events (§2).
- **Could regress:**
  - the S&D panel, if the effect split misroutes a publish. A test pins
    that the panel still receives every S&D publish;
  - the bridge, if the keyword lookup errors inside `xg_draw_window()`.
    It is wrapped in `pcall`, like `is_express_target`.

## 8. Verification plan

- **Unit tests** with recorded `comm.quest` packets for every action in
  §3.
- **Corpus replay:**
  - a quest pin per session (actions seen, quests started, killed and
    completed);
  - invariants:
    - a `killed` leaves the quest killed;
    - a `comp`, `fail` or `timeout` leaves no open quest;
    - a `start` names a target.
- **S&D host fixture,** the existing rig with the real installed plugin:
  - a recorded `cp check` list drives a redraw;
  - the tracker holds S&D's targets with their keywords;
  - the panel stream still gets the JSON.
- **Bench:** B6, A/B against a same-day control, to confirm the GMCP
  table entry costs nothing per line. No new bench is needed, since no
  per-line work is added.
- **Live (you):**
  - take a quest and watch the Targets tab;
  - start a campaign and compare the tab's targets and keywords with the
    S&D panel;
  - join a GQ while on a campaign, and watch the list follow S&D's;
  - reconnect mid-campaign.
