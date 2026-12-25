# Unfinished lines: dinv on a new character, and unseen login questions — proposal

Status: approved 2026-12-25 ("Build both"), all three questions as
recommended. Decision: D-151.

## 1. What goes wrong

Aardwolf sends some text without ending the line: a new character's prompt, and
every question at login. Proteles only acts on a line once it ends. Two
problems follow, on both platforms.

**dinv never finishes on a new character.** dinv marks the end of each request
with `echo { DINV fence 7 }` and waits for that line on its own. A new
character's prompt has no line break after it, so the marker arrives as

```
[160/160hp 150/150mn 550/550mv 0qt 1000tnl] > { DINV fence 7 }
```

and dinv never sees it. From the macOS recording of 2026-12-25 12:29:

| Marker | Arrived | Result |
|---|---|---|
| 7, 15, 23, 31, 47, 58, 67 | stuck to the prompt | "Skipped…", "TIMEOUT!", or still waiting at quit |
| 39, 55 | alone, because the game had just sent a blank line | dinv moved on |

After 39, dinv's next step failed the same way: `{eqdata}` arrived stuck to the
prompt. So this isn't dinv's bug. **Any** trigger that expects the start of a
line can miss on such a character.

**Login questions appear only after they're answered** (#126). `What be thy
name, adventurer? `, `Password: ` and `Choose your race…` stay hidden until a
later line completes them. The same recording shows it through the whole of
character creation.

## 2. Why: D-35 rests on something Aardwolf doesn't do

The Aardwolf MUSHclient package has a plugin for the first problem,
`aard_prompt_fixer`: "If your prompt does not end in %c then anchored triggers
will not fire consistently, as some lines will get stuck on the end of your
prompt." It asks the game for the prompt and adds `%c`, a line break.

We dropped it. D-35, verbatim:

> `aard_prompt_fixer` → native: flush the pending line on `IAC GA` so a prompt
> is its own `Line`; drop the plugin (the server-side mutation was the wrong
> layer)

`IAC GA` is a telnet signal that marks the end of a prompt. The port list noted
that we still had to confirm Aardwolf sends it. **It doesn't:** none in 150
recordings, nor the similar `EOR`. Older characters work because their prompts
already end with `%c`.

## 3. Fix 1: bring back the prompt fixer (urgent)

A native plugin, **Prompt Fixer**, doing what the package's does:

1. When the character enters the game, ask for its prompts (GMCP
   `request prompt`, answered by `char.prompts`).
2. If the normal or the battle prompt doesn't end in `%c`, add it with
   `prompt …%c` or `bprompt …%c`, and say so in the output.
3. Ask again when the game says "Prompt set to", so a prompt changed later is
   fixed too.
4. If the result would be over the 80 characters the package allows, change
   nothing and explain what to type.

It is on by default and can be turned off in Plugins, like the other native
plugins. It changes a setting stored on the character, once. MUSHclient makes
the same change.

**Not included:** the package also tidies spaces and colours at the end of
prompts that already have `%c`. That isn't needed here.

**Rejected:**

- *Splitting the prompt from what follows, in the app.* dinv sends several
  commands together, so prompt and answer often arrive in one piece with
  nothing between them. We would have to recognise every prompt a player can
  compose, on every line.
- *Cutting a line when it pauses.* Ordinary lines arrive in two pieces up to
  1.3 seconds apart (589 cases in the 150 recordings). This would break them.
- *Changing dinv's marker.* It would fix the marker, but not `{eqdata}`, S&D or
  your own triggers.

## 4. Fix 2: show login questions (#126)

Until the character is in the game, text that has been waiting for 300 ms is
shown in a line of its own, directly under the output and in its style:

```
  Welcome to Aardwolf! First you need to choose the character name …
  ---------------------------------------------------------------------------
  Please enter the character name you would like to use :
  [ Send command…                                               ]
```

When you answer, the question moves into the output above your answer, so the
exchange reads in order. Today your answer comes first and the question after.

- Triggers and plugins still see each line once.
- It stops once the character is in the game (`char.status` state 3), so play
  and its speed aren't touched. In the 150 recordings, the only unfinished text
  after that point was the new character's prompt, which fix 1 handles.
- Autologin keeps matching as it does now.

**Rejected:** drawing the question inside the output and replacing it when the
line completes. Both apps' output views would have to edit text already drawn,
for something seen only at login.

## 5. What could regress, and how it is checked

- **Fix 1** sends up to three extra messages at login. If the game never
  answers, nothing changes.
- **Fix 2** touches how a typed answer is added to the output before login.

**Tests,** each failing without its fix: the recording's own bytes through the
pipeline, with a prompt with and without `%c`; prompts with colour codes at the
end, too long, empty, and already right; a question shown, answered, and in
order; a line that arrives in two pieces isn't cut.

**By me:** the Simulator against my local test server, sending the same
unfinished prompt and questions.

**By you, on the Mac:** log in with the new character, see the note about the
prompt, then run `dinv build confirm`. I haven't seen the game answer
`request prompt`, since no recording has it. The package relies on it, but only
a live login proves it.

## 6. Questions

1. **Bring back the prompt fixer, replacing that part of D-35?** *(recommended:
   yes. It's what dinv, S&D and most plugins were written against.)*
2. **Show login questions on a line of their own until you're in the game?**
   *(recommended: yes)*
3. **Also silence notifications until then?** The same recording has a false
   "Low HP" while the character was being created. *(recommended: yes, it's
   small)*
