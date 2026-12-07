# S0b item 8 — the documented model (proposal)

> **Status: approved 2026-12-07** (with the journey walk; only S0b's own status in the plan). No code. Tracking: #84.

## 1. Scope, verbatim

D-129 (3), the order: "…floor items (opening with a recordings study…);
and `docs/STATE_MODEL.md`, which grows with each item."

`S0B_SCOPE_PROPOSAL.md` §3, item 8:

> **The documented model.** `docs/STATE_MODEL.md`: each entity, its
> handle, its feed, how it is verified, and its consumer. This is the
> exit's "documented" clause; it grows with each item.

The exit (#84):

> A documented state model with each entity traced to a verified feed,
> consumed by at least one real surface, and validated against recorded
> sessions.

The 2026-12-02 arc review (finding 6) recommends adding **a journey walk to
item 8**: each `LENS_DESIGN.md` journey checked against the finished
model's handles. That recommendation is the review's, not D-129's (see Q1).

### My reading

Items 1–7 each added their own section to `STATE_MODEL.md`, so most of the
document already exists. Item 8 is the **close-out pass** that makes the
document meet the exit clause as a whole, and then closes S0b. It is
documentation only: no code, tests or baselines change.

## 2. What changes

### A. `docs/STATE_MODEL.md`, close-out

1. **A summary table at the top.** One row for each of the 10 `Entity`
   cases (`occupants`, `keywords`, `room`, `exits`, `vitals`, `combat`,
   `items`, `spells`, `targets`, `floorItems`), with the five things the
   scope names: handle, feed, how it is verified, consumer. Each row links
   to its section. This is the exit's "each entity traced to a verified
   feed" in one place.
2. **A Frame section (item 1).** Today the frame's rules are spread across
   the introduction and the item sections. They get one section:
   - `Change` and its entity set;
   - `NativePlugin.onStateChange`, which tells plugins of every change;
   - the UI's at-most-once-a-second refresh for vitals, combat, items and
     spells;
   - feed status and its kinds (tag block, tag line, GMCP, solicited,
     plugin);
   - "feed absent is not empty";
   - the corpus replay and its pinned baselines (how to run it, how to
     re-pin, and that re-pinning is user-gated).
3. **Fix drift against the code.** I'll check every claim, type name and
   count in the document against the source. Already found:
   - the introduction's tab list omits the Targets tab (item 6);
   - the list of design documents stops at item 6;
   - "grows with each item" becomes the finished state.
4. **What S0b leaves out**, in one list, each item with its home:
   - `{scan}` and `room.wrongdir` (#91);
   - switching feeds on (#87);
   - keyring and vault contents;
   - players, which are counted but never named;
   - the contents of floor containers;
   - acting on floor items and recognising the outcome (#92).

The item sections stay as they are, apart from drift fixes. Each was
reviewed and approved with its item.

### B. The journey walk, as `LENS_DESIGN.md` §8

Each journey in `LENS_DESIGN.md` §3 (navigating; quests, campaigns and GQs;
combat; inventory; comms) gets a table with these columns:

- the verb;
- the handle it needs;
- where that handle is in the model, by type and field;
- a verdict: **in the model**, **join** (both halves are in the model, and
  a lens links them), **owner** (by design another owner holds it, such as
  the Mapper or `ChatStore`), or **gap**.

Every gap is pointed at an existing issue or gets a new one. §3's tables
stay as written, since D-121 was decided on them, and a line at §3's top
points to §8.

Reading the code for this proposal, I expect the walk to find the
following. The walk itself confirms or corrects each one.

| Expected verdict | Journeys |
|---|---|
| In the model | walk an exit (`RoomExits.Exit.command`); goto a neighbour (`destination`); custom exits; attack a *named* occupant (`keywords`); act on a carried, worn, bag or portal item (objectid); cast (spell number and name, attack or spellup, recovery, last failure); get or examine a floor item (`FloorKeywordBook`); `xcp` a campaign or GQ target (S&D index and stored keyword) |
| Join | attack the **quest** mob, since `comm.quest` gives a name only, which a lens matches against the named occupants' keywords; aim at the **current enemy**, since `char.status` gives a name only, joined the same way |
| Owner | goto an arbitrary room (Mapper); channels and tells (`ChatStore`); S&D commands (a plain string) |
| Gap | an occupant nobody has considered has no handle, and S0b sends nothing, so a lens has to send `consider`; `give <item> <player>` has no handle, because players are never named; `{roomobjs}` gives no item type, so a container or portal on the floor isn't known as one, and its contents aren't modelled |

### C. Closing S0b

After you've reviewed A and B:

- tick item 8 on #84;
- close #84 with a comment that maps each clause of the exit to its
  evidence: the document, the verified feeds, the consumers or the State
  inspector (D-129 (1)), and the replay with 618 sessions and 0 violations;
- mark S0b complete in `IOS_PORT_PLAN.md`, worded like S0a's and S1's
  "*Met …*" lines.

## 3. What does not change

- No code, tests, baselines or measurements. Nothing runs per line, so
  there's no measurement plan.
- No new entity, and no gap fixed inside S0b. Gaps are recorded and filed.
- `LENS_DESIGN.md` §3–§5 keep their 2026-08 text.
- No D-NN entry. The arc review's other open items (the D-NN for #87's
  move, the plan v0.6 update, filing I0b–I10) stay separate; see Q2.

## 4. Options

- **Where the walk lives.** In `LENS_DESIGN.md` §8 (recommended), because
  journeys belong to the journey document and `STATE_MODEL.md` stays
  organised by entity.
  - *Rejected:* a journey section in `STATE_MODEL.md`. It mixes the two
    views.
  - *Rejected:* rewriting §3's status columns in place. That loses the
    snapshot D-121 was decided on.
- **How much of `STATE_MODEL.md` to restructure.** A summary table, a Frame
  section and drift fixes (recommended).
  - *Rejected:* rewriting every section into one template. The sections
    differ because the entities differ. A rewrite would re-open text you've
    already approved, for consistency alone.

## 5. Impact

Documentation only, so nothing changes at runtime. The risk is a document
that disagrees with the code; the check in A.3 guards against it. The walk
may find a gap that matters to a lens. If it does, it gets an issue and
your call on when it's built. It doesn't widen S0b.

## 6. Questions

- **Q1.** Include the journey walk (B) in item 8? It comes from the arc
  review, not D-129. Recommended: yes. It's the only check of usefulness
  before I6, and it's on paper.
- **Q2.** Should closing S0b (C) include the plan's S0b status with a
  commit for each item (review finding 9)? Or should all of the plan's
  v0.6 work stay a separate task? Recommended: only S0b's own status line
  and per-item commits here; the rest of v0.6 stays separate.
