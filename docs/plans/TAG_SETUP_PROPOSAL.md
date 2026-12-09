# #87 — first-use setup of the game feeds Proteles reads (proposal)

> **Status: approved 2026-12-09.** Q1 and Q4 are answered in §8, and the
> command's arguments are `on`/`off`. Q2 and Q3 went as recommended and are
> recorded as D-133: `eqdata`/`slist` at each login after acceptance, and
> `EXITS` is checked. Tracking: #87.

## 1. Scope, verbatim

#87:

> In the fullness of time, a **first-use setting or dialog** should recommend
> the families Proteles' lenses use and offer to enable them, once, with the
> scroll/paging consequence stated. […] Per D-122 this is a wholesale
> recommendation, not a per-family customisation surface.

D-130 (1): #87 "moves from I6 to the I0b/I1 boundary […] #87 is a designed
first-use flow, not a one-line default. It stays a wholesale recommendation
[…] and S0b's listen-only rule is unchanged."

D-131 (4): "Its families include `roomchars`, because S&D, which turns it on on
macOS, arrives only in I8. The first-use flow also offers once to send `eqdata`
and `slist`, since nothing in Proteles' own code solicits them and worn items
and spells otherwise stay absent on a fresh install. The player accepts the
offer; S0b's listen-only rule (D-129) is unchanged."

The user's design (2026-12-09):

> the first time a user runs Proteles going forward, we check the status of
> tag families and whatever else is required, then offer the player a chance
> to enable those, either in-game, or via a graphical interface, explaining
> why, and explaining the trade-offs. This needs to be done per character, not
> per world - as this setting is kept server-side, per character, by Aardwolf.
> Another option (after this check has been done the first time around) would
> be to check status again after login, warn (text only) if something we miss
> is disabled, and offer to re-enable. We'd also want to offer a chance to
> "turn off checks/warnings".

D-123 is unchanged: `CHANNELS`, `TELLS` and `SAYS` are never enabled.

### My reading

For each character, on its first login with this feature:

1. Proteles checks the settings it reads.
2. If any are off, it offers, once, to turn them on. The offer says what
   each one is for and what turning tags on costs.
3. The player picks one of three:
   - Proteles turns them on;
   - Proteles shows the commands, for the player to type in-game;
   - no.

At every later login it checks again, quietly. If something it reads has
been turned off, it says so in one line of text, with how to fix it. The
player can turn these checks off, per character.

It ships on macOS first (it's MudCore and MudUI), and iOS inherits it at the
I0b/I1 boundary.

## 2. What the game offers (from the recordings)

**Tag families.** The bare `tags` command answers with one fixed table:

- a header line, `Tag Name … Status`;
- a dashed rule;
- one row per family, `NAME  description  YES|NO`;
- a final line, `Global tags option (tags on/off) is On.`

`session-20260907-070552` has it in one piece, even mid-combat. In
`session-20260903-150601` it came after the map and the room description
from the same moment, so other output can arrive first. No code parses it
today.

**`invmon`.**

- It's a toggle, not a tag family. Typing it flips it, with "You will now
  see inventory update tags." or "You will no longer see inventory update
  tags."
- Its state can be read **without flipping it** through GMCP: a `config
  invmon` request gets `config { "invmon" : "YES" }`.
- dinv already does this at login: the reply appears 44 times in this week's
  recordings.
- Proteles keeps the reply only raw (`latestGMCPByPackage`). Nothing reads
  it.

**Tag families are not `config` options.** `help config`, `config` and
`config all` (`session-20261209-121405`, 12:39–12:40) list neither the
families nor `invmon`, yet GMCP answers for `invmon`. So the listing doesn't
settle whether GMCP would answer for a family. Not worth a probe (Q1): the
`tags` table is the source.

**What's already sent at login:**

- **Search-and-Destroy** sends `tags roomchars on` and `tags scan on` when
  the character state is 3, 8, 9 or 11. It gags the confirmations
  (`Search_and_Destroy.xml:806-807`, `:10128`, `:10143`).
- **Rich Exits**, when enabled, sends `tags exits on` once per connection, on
  the first `room.info` (`SessionController+Inbound.swift:422-430`). It gags
  `Tag option exits turned ON`.
- **dinv** never turns `invmon` on. It only warns when it's off.
- **Nothing sends `eqdata` or `slist`** except dinv's own `eqdata`, as part
  of its inventory refresh.

## 3. What Proteles reads, and why

| Setting | Read as | What needs it | Today |
|---|---|---|---|
| Global tags (`tags on`) | the `tags` table's last line | every family below | on for your characters |
| `ROOMCHARS` | `{roomchars}` | who's in the room: Consider, the occupants model | S&D turns it on |
| `ROOMOBJS` | `{roomobjs}` | floor items | on only by hand |
| `SPELLUPS` | `{affon}` `{affoff}` `{recon}` `{recoff}` `{sfail}` | spells, affects and recoveries; their sound events | on only by hand |
| `SKILLGAINS` | `{skillgain}` | the spellbook staying current; its sound event | on only by hand |
| `invmon` | `{invmon}`, `{invitem}` | carried, worn and bag items staying current | dinv warns when it's off |

`EXITS` is checked too (D-133): `{exits}` adds closed doors, the exit list
in unmappable rooms and custom exits' presence. Rich Exits keeps its own
preference and login command. `SCAN` is #91's.

**The cost**, to be stated in the offer, from `help tags`: *"If tags are
enabled, scroll will be disabled, to prevent any interference from paging
prompts."*

**The markers.** Proteles' "Clean Aardwolf tag markers" preference
(`gagTagLines`) is **off by default**. With it off, a family turned on shows
its raw markers in the output, e.g. `{roomchars}` and `{/roomchars}` around
the room's occupants. Your own setting is on. So turning families on for a
new player must also turn clean markers on, and the dialog says it will.

## 4. What changes

**MudCore: `FeedSetup`, a pure value type.**

- It parses the `tags` table (header, rows, global line) into a family →
  on/off map.
- It reads GMCP `config invmon`.
- From those, it works out what's missing for Proteles, and the commands
  that would fix it:
  - `tags on` if global tags are off;
  - `tags <family> on` for each family that's off;
  - `invmon` only when GMCP says `NO`. Sending it when it's already on
    turns it **off**, so it's never sent blind.
- It's tested on the tables from the recordings, including one where other
  output arrives before the table.

**MudCore: `SessionController+FeedSetup.swift`, the orchestration.**

- **When:** once per connection, after plugins activate and the first
  in-game `room.info` is handled.
  - By then, S&D's and Rich Exits' own `tags … on` are on the wire.
  - Commands reach the game in order, so the `tags` table we read reflects
    them.
- **The check:**
  - It sends `tags` and GMCP `config invmon` (Q1 may replace the first).
  - It gags the table: the header, rule, rows and global line, but only
    while a check is open, and only lines with the table's shapes. Each
    gagged line goes to the transcript with the reason `feedsetup`.
  - The check closes on the global line, or after a time limit. On timeout
    it gives up and gags nothing more.
- **If something is off:**
  - On the character's **first** check, it offers the dialog.
  - **After that**, it prints one line, for example: *"Proteles: ROOMOBJS
    tags are off, so floor items won't appear. Type `feeds on` to turn it
    back on, or `feeds off` to stop these checks."*
- **Turning things on:** it sends the commands and gags their confirmations
  (`Tag option X turned ON`, the `invmon` line), as Rich Exits does. It also
  turns Proteles' "Clean Aardwolf tag markers" on, if it's off. Then it
  re-checks once, to confirm.
- **The one-time requests** (D-131 (4)): on acceptance, it sends `eqdata`
  and `slist` once, with replies read by the state model as today (Q2 asks
  whether it should be every login instead).

**Per character.**

- The key is the character's name from GMCP `char.base`, not the world
  profile's autologin name: the setting is the server's, per character.
- A small `CharacterFeedSetupStore` keeps, per character: whether the
  first offer has been made, and whether checks are off. It's a JSON file
  under `~/Documents/Proteles/State/characters/`.

**A console command**, for the in-game path and the text warnings: `feeds`
(the name can change later, Q4).

- `feeds` runs the check now and lists what's on and off.
- `feeds on` turns the missing settings on, and turns the login checks back
  on if they were off.
- `feeds off` turns the login checks off for this character. It never
  turns a game setting off, and its help line says so.

**MudUI: the dialog**, cross-platform SwiftUI so iOS reuses it.

- It's presented the way the mapper-migration prompt is: MudCore yields the
  offer on a stream, and the app shows it.
- **Content:**
  - what's off, each with one line on what it's for;
  - the paging cost, in the game's words;
  - **Turn these on**;
  - **Show the commands**, which prints them to the output for typing
    in-game;
  - **Not now**;
  - a **Don't check this character again** box.
- **Settings:** a per-character "Check game feeds at login" switch, in the
  same place.

## 5. What does not change

- **D-123:** `CHANNELS`, `TELLS` and `SAYS` are never touched.
- **S0b listens only (D-129).** The model still switches nothing on. This
  flow does, and only with the player's yes.
- **S&D, Rich Exits and dinv** keep their own login commands and warnings.
- **Nothing is turned off**, ever, by this flow.
- **The state model's feeds**, parsing and the State inspector.
- **Players who say no or turn the checks off** see nothing more for that
  character.

## 6. Options considered

- **Turn everything on silently at login.** *Rejected:* it changes
  server-side settings without consent and costs the player paging, which
  #87 and D-130 rule out.
- **Infer "off" from feeds never seen** (the State inspector's "not seen
  this connection"). *Rejected:* silence isn't proof. An empty room sends
  no `{roomobjs}` items, and a character who never casts sends no
  `{affon}`.
- **Probe `invmon` by toggling it twice.** *Rejected:* GMCP reads it
  without touching it.
- **Use per-command `commandtags`** (`rank 1 tags`) instead of families.
  *Rejected:* it covers single commands, not the live room and affect
  lines.
- **Key on the world profile.** *Rejected:* Aardwolf keeps these settings
  per character, and one profile can log in different characters.

## 7. Impact

- **Visible:**
  - One dialog per character, the first time.
  - Then, normally nothing. A one-line warning appears only if something
    Proteles reads has been turned off.
  - On acceptance, the game's paging goes off for that character. The
    dialog says so before anything is sent.
- **Per line:** one boolean check in the line path ("is a feed check
  open"), and the table-shape match only while one is. **Measurement plan:**
  B6 (the per-line engine bench) A/B against a same-day Release control.
  Expected: noise-level. If not, I stop and report.
- **What could regress:**
  - Gagging something that isn't the table. Guarded by the open window,
    the exact shapes and the timeout.
  - Fighting another plugin's login commands. Guarded by checking after
    they're sent.
  - Toggling `invmon` off by mistake. Guarded by never sending it unless
    GMCP says `NO`.
- **Live test plan:**
  - your main character (everything on: nothing offered, nothing printed);
  - a character with families off (the offer, each of its three answers);
  - `invmon` turned off by hand (the one-line warning, then `feeds on`);
  - `feeds off`, then `feeds on`;
  - clean tag markers off before accepting: on afterwards, with no raw
    markers in the output.

  On the test port too, if you'd like to try a fresh character.

## 8. Questions

- **Q1. Answered:** no probe. The `tags` table is the source (§2).
- **Q4. Answered:** `feeds` for now. The name can change later (an official
  client would give Aardwolf's staff a say), and the arguments are `on` and
  `off`.
- **Q2. Open: `eqdata` and `slist`, once or at every login?**
  - **How the model works.** These are baselines, not fixed values. The
    model takes one full list, then keeps it current from the game's own
    tags:
    - worn items from `eqdata`, then each `{invmon}` wear (2) or remove (1);
    - the spellbook from `slist`, then each `{skillgain}`;
    - affects and recoveries from the spellup tags.

    It doesn't need a new list every time your gear or practice changes.
  - **The gap is reconnecting.** The model starts **empty on every
    connection**: it isn't saved between sessions. A one-time send (D-131
    (4)'s "once") gives a baseline for the first session only. After that,
    worn items and the spellbook stay unknown until something asks.
    - dinv's refreshes ask for `eqdata`.
    - A spellup plugin like Hadar's asks for `slist`, and the model reads
      any list on the wire, whoever asked.
    - A player without those has none.
  - **Recommended:** after the player says yes once, send `eqdata` and
    `slist`, both hidden, at each login. That's per connection, not per
    gear change, and the tags do the rest.
  - **Two caveats:**
    - D-131 says "once", so this needs a short D-NN entry if you agree.
    - A full `slist` is about 620 lines; it's hidden, but it's real
      traffic. `slist learned` is shorter, but leaves out unlearned spells
      (proposal S0B_ITEM5 Q4).
- **Q3. Open: `EXITS`.**
  - **No: exits are parsed whether or not Rich Exits is on.** The model's
    main source is GMCP `room.info`, which lists the room's exits and where
    each leads.
  - **What the `{exits}` tag adds** (§ Exits in `STATE_MODEL.md`):
    - closed doors, shown as `(east)`;
    - the exit list in unmappable rooms, where `room.info` lists none;
    - that a custom exit exists (`other`).
  - **So the question** is only whether this flow should also offer `EXITS`
    to players who don't use Rich Exits, for those three details.
    - Once any family is on, the paging cost is already paid, so `EXITS`
      adds none.
    - With clean markers on, it adds nothing visible.
  - **Recommended: include it.** Rich Exits keeps its own preference and
    login command, and this check just finds it already on.

## 9. Results (2026-12-09)

**Built as approved**, with two corrections found while building:

- **The header can follow a prompt on the same line.** Your `config`
  recording shows the game doing this for its own table, so the reader finds
  `Tag Name` anywhere in the line.
- **The first-login offer appears even when nothing is off.** It still asks
  about the baselines (D-133). The dialog then reads "Everything Proteles
  reads … is already on" and offers "Yes, keep them current".

**What wasn't built:** a separate Settings switch per character. The
dialog's "Don't check this character again" box and `feeds on`/`feeds off`
cover it.

**The measurement.** B6 times `ScriptEngine.process`, which this change
doesn't touch, so a session-level bench, **B11**, times
`appendLineThroughScripts` over 150,000 lines of the largest recording. It
ran in Release, five interleaved pairs, against `057a4ec0` (control):

| Build | Control µs/line | Change µs/line |
|---|---|---|
| First (an `async` check on every line) | 7.78–7.84 | 7.97–8.05 (+2.6%) |
| Guarded by the boolean, as proposed | 7.69–7.82 (median 7.79) | 7.82–7.91 (median 7.88) |

The guarded build is still higher in all five pairs, by about 0.09 µs
(≈1%), with ranges that nearly touch. The user accepted that on 2026-12-09.
It's under 1 µs for a nine-line kill burst.
