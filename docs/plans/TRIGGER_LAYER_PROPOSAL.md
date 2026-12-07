# TriggerEngine joins the semantic layer (proposal)

> **Status: proposal, awaiting approval.** No code. D-130 (4): post-S0b work
> with its own proposal and issue. Tracking: #107.

## 1. Scope, verbatim

D-130 (4):

> **`TriggerEngine` joins the semantic layer later.** It is post-S0b work with
> its own proposal and issue, not reopened S0a scope; until then the plan names
> the matchers that stay outside the layer (`TriggerEngine`, and `SpeechFilter`
> by D-126)

The argument it closes (`IOS_PORT_PLAN.md` §1.5): Proteles runs three line
matchers over the same text (`SoundEventClassifier`, `NotificationMatcher`,
`TriggerEngine`), and they are "partial implementations" of one layer. S0a
brought in the first two. The third still matches on its own.

### My reading

"Joining" can mean three different things, and only one of them fits how
triggers work. Section 2 shows why. My reading is that triggers **produce
events**, the way S0a item 4 made `NotificationMatcher`'s rules produce
them. Trigger matching keeps its place in the pipeline, and its behaviour
doesn't change.

## 2. What triggers are, and why that constrains "join"

`TriggerEngine` is not a classifier. It decides and acts:

- It matches the **raw** line, before any gag, in `ScriptEngine.process`
  (`ScriptEngine+Process.swift`). Its firings *make* the gag decision.
- Each firing sends text, runs Lua, restyles the line, and can stop later
  triggers (`StopEvaluatingTriggers`). Those are MUSHclient semantics that
  plugins depend on: S&D's trigger groups, dinv's one-shot triggers, the
  sequence-and-match-text order.
- It holds user triggers (GUI-authored, no owner) and plugin triggers
  (`automationOwners[id]` set), in one ordered list.

The layer, by contrast, classifies what happened and fans it out. Prose
events publish only from displayed lines; structural events publish
regardless of display (D-128). One part of triggers is already on the layer:
a trigger's `sound` emits an event (`TriggerSound.event(for:)`, source
`.pattern(rule: "trigger.<name>")`) whether or not the line is shown, as
MUSHclient plays a sound for an omitted line.

## 3. Options

**A. Firings produce events (recommended).** Every firing of a *user*
trigger also emits one `SemanticEvent`:

- name `trigger.<name or id>`;
- category `.custom`;
- source `.pattern(rule: "trigger.<name>")`;
- payload: the captures, numbered and named.

It publishes regardless of display, like the trigger's sound, because a
trigger fires on the raw line and gagging is often the point. The `sound`
action becomes a property of that same event, not a second one. Matching,
ordering, gags, sends and scripts are untouched.

This mirrors S0a item 4 exactly. `NotificationMatcher` keyword rules
already emit `rule.<id>` events for the other kind of user-authored line
pattern. After A, every user-authored matcher feeds the layer, and a lens
or notification can react to "my trigger X fired" without its own matcher.

**B. One shared match pass.** Move trigger matching into the
classification point, so each line is matched once for the vocabulary,
notification rules and triggers together.

*Rejected:* the layer runs after the gag decision that triggers make, so
triggers can't move behind it without changing what gets gagged. It would
also put every plugin's trigger on the layer's guard, and the layer is off
unless a consumer wants events (`wantsSemanticEvents`). It's the largest
change to the per-line hot path in the codebase, with no reader asking for
it.

**C. Triggers keyed on events** ("when a `level_up` event happens, run
this").

*Rejected for V1:* that's a user-defined rule over events. D-122's
wholesale-V1 principle excludes it, as S0a item 4 did for notifications.
Re-openable if lenses show a need.

## 4. Open questions

- **Q1. User triggers only, or plugin triggers too?** Recommended: user
  triggers only. Plugin triggers fire constantly (S&D's scanners, dinv's
  capture triggers) and mean nothing to a lens: their plugin already acts
  on them. §1.5's "GUI-authored" matcher is the user's. Plugin triggers
  keep emitting only when they carry a `sound`.
- **Q2. Is there a reader?** D-120 asks for a named consumer. Today's only
  reader is the cue map, which already hears trigger sounds. The plan's
  reader is I6: a lens can show "my trigger fired" as a card or chip. That
  makes A an enablement seam in the S-arc's sense (built ahead of its
  consumer, D-121), which is why D-130 placed it after S0b. Should it be
  built now, or when I6 names the lens that reads it? Recommended: build
  it before I6, because it's small, and record the reader in its proposal
  under I6.
- **Q3. One event per firing, or per line?** Recommended: one per firing,
  because each trigger is its own rule, as with notification rules.

## 5. Impact

**Behaviour.** None visible. Triggers match, gag, send and script exactly as
today. A trigger with a `sound` plays it once, as now. Native plugins that
listen to events (the soundpack) hear one more kind of event and ignore it,
because it isn't in their vocabulary.

**Performance.** The cost is per *firing*, not per line. Each user-trigger
firing adds one event build and one `nativePlugins.emit` fan-out. A firing
already sends or runs Lua, which costs far more. Lines with no firing pay
nothing. Measurement plan, before code: B6, the per-line engine bench, on
a corpus slice with the user's real triggers loaded, A/B against a
same-day Release control. Also count firings per kill in the burst bucket
(the ~7–9 lines after a kill), normalised per kill.

**What could regress.**

- The trigger-sound event: it must become the same event, played once,
  with its category cap.
- The `rule.` and `trigger.` name spaces must stay disjoint.
- The replay baselines will gain `trigger.*` events wherever a recording's
  session had user triggers: a reviewed re-pin.

## 6. What does not change

- `TriggerEngine`'s matching, ordering, `continueEvaluation`, one-shots,
  groups and `StopEvaluatingTriggers`.
- Plugin triggers, apart from Q1.
- `SpeechFilter`, which stays outside the layer under D-126.
- The persisted `Trigger` format.
- Nothing becomes keyed on events (C).
