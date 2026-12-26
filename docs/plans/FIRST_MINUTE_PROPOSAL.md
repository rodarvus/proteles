# A new player's first minute on iPhone — proposal

Status: approved 2026-12-26 ("Build all four"). Decision: D-153. Questions 2 to
4 were built as recommended. Issue: #127.
Mockups: [first-minute/mockups.html](first-minute/mockups.html) (open it in a
browser).

## 1. Scope, as written

From #127, verbatim:

> - **The app opens on Aardwolf's connection form** (host, port, encoding), with
>   Connect in the corner. It works in one tap, but nothing says what to do.
> - **Aardwolf's welcome picture is drawn for 80 columns** and wraps into noise
>   on an iPhone, just above the line that says to type `NEW`.

I read this as: from opening the app to standing in the first room, able to
move. The issue names the first two screens; §2 shows that the same player hits
more trouble before they can play. §7 (Q1) asks whether to take all of it.

## 2. What happens today

I installed the current build on a new iPhone 17e simulator, our narrowest
current screen. I connected to the live game as far as the name question. From
there I replayed the character creation recorded on the Mac on 25 December
(`session-20261225-122951`) from a local server, so no character was created.

| Step | What the player sees |
|---|---|
| Open the app | A form: name, host, port, encoding, two switches. A clean iPad opens on it too |
| Connect | The picture, folded into noise. The way in is one word in quotes, wrapped over two lines |
| About a dozen questions | Each is typed. The keyboard leaves room for about 25 rows |
| Choose a class | The page needs 36 rows, so four of the seven classes are off the top. The race page needs 51 |
| In between | `[LevelDB] Loaded (disabled). Use 'ldb on'…` appears during creation, and two dinv notices on entering the game |
| First room | `Sorry Rowan, I don't understand you.` That answers `maptype 5`, which Proteles sends by itself. Both new characters in the recordings got it; an established one didn't |
| A few seconds later | The "Game feeds" sheet asks about `ROOMOBJS`, `SPELLUPS`, `SKILLGAINS` and `invmon` |
| Next launch | The form again. The password they chose wasn't kept, so they type both name and password |

**Why the text looks broken.** Aardwolf breaks its own lines at up to 80
characters. An iPhone shows 55 at our 11 pt size, so each long line breaks
again: 111 of the 141 lines of text up to the first room are too wide.

**What helps us.** Aardwolf clears the screen before each page of questions, so
the welcome picture scrolls out of sight as soon as `new` is sent. And our
autologin can already send a name with no password.

**What others say.** Apple advises getting a new player into play quickly,
without menus or splash screens first, and putting off setup that isn't
essential. Nielsen Norman Group advises against tutorial screens. So this
proposal adds no tour and no tips.

## 3. What changes

Four parts. Each works without the others.

### A. A start screen (mockups 1, 2 and 7)

- **Create a Character** connects and answers the first question with `new`.
  The player lands on "choose the character name".
- **Log In** asks for a name and password and connects. With *Remember* on, it
  fills in the autologin we already have.
- *Import from Mac…*, *Connections* (today's list and form) and *About* sit
  below.
- It shows only on an untouched install: one world, unedited, and nobody has
  logged in yet. **You would never see it on your iPad.**
- On later visits the iPhone opens on the list of worlds, not inside the form,
  and each row has its own Connect button.
- **`new` is sent once and never repeated.** Today a dropped link replays the
  login. Without this rule, a new player whose connection drops would be
  started on a second character.

### B. The welcome picture fits (mockup 3)

Lines that arrive before the first question are drawn small enough for 80
columns: about 7.75 pt on this phone. The picture is whole and the text in it is
small but readable. The question below it stays at normal size. Nothing after
the first question is affected.

With A in place, only a player who connects without a saved login stops here.

### C. Answers as buttons (mockups 4 and 5)

While a question waits, a row above the input offers its answers. They're read
from the game's own text, never from a list of ours:

| Aardwolf writes | Buttons |
|---|---|
| `[Y/N/back]`, `[Male/Female/Androgyne]` | One each |
| `Mage     : High powered…`, and "Other races available" | One per name |
| `1.)` `2.)` `3.)` | 1, 2, 3 |
| `(optional)`, `[ Press return to continue ]` | Skip, Continue |

- A button sends exactly what typing it would.
- When there are buttons, **the keyboard steps aside**. That leaves about 48
  rows less the buttons, so the class page fits whole. Tapping the field brings
  the keyboard back. Only the name, password and email questions need it.
- If we recognise nothing, the row is absent and typing works as today.
- The movement pad, buttons and panels wait until the character is in the game.
- The field says what's wanted: "Your answer" or "Password", not "Send
  command…".

### D. A quiet arrival (mockup 6)

- **The keyboard goes down on entering the game**, so the pad appears with N
  lit, as the game says to go north.
- **"Save Rowan's login?"** once, for a player who typed a password. The
  password is held in memory until they answer, then goes to the keychain or is
  forgotten.
- **The feeds offer waits** while a character is at level 1 with no remorts or
  tiers. It comes at the first login after that. This changes when the offer of
  D-131 (4) and D-133 is made, not what it does. Until then, Consider and the
  item lists have less to work with. `feeds on` still works at any time.
- **Start-up notices stay off the screen:** LevelDB's, dinv's two, and the
  game's reply to our own `maptype 5`. They remain in the recording.

## 4. What does not change

- What the game sends, and what's recorded. The picture stays in the scrollback.
- The Mac app, except the start-up notices if you want them gone there too (Q4).
- Existing installs: worlds, logins, layout. The one difference is the list
  opening first on iPhone, with Connect on the row.
- How room text wraps in play, and where the controls sit.

## 5. Where it goes in the code

- **MudCore:** a value type that turns the current page and question into
  answers, tested on the recorded pages; a one-time login plan; the feeds rule,
  beside today's; the `maptype` reply hidden by the plugin that asks for it.
- **MudOutputView_iOS:** the smaller size for lines before the first question.
  It is decided once per connection and is off after the first answer, so it
  adds nothing per line in play.
- **iOS app:** the start screen, the login sheet, the answer row, the save card.

## 6. Options I rejected

- **A native character creator**, with pickers for class and race. It looks best
  in a screenshot. But we would be copying Aardwolf's rules into the app, and it
  breaks whenever they change a question. C gets most of the ease from the
  game's own text.
- **Connecting by itself on first launch**, so the first screen is the live
  picture. It saves one tap. It also connects people who came to import from a
  Mac, and leaves someone with no network looking at an error.
- **Hiding the picture.** It's Aardwolf's front door, and it does fit.
- **Smaller text for the whole creation.** At 7.75 pt the picture works, but
  whole pages of reading don't.

## 7. Questions

1. **All four parts, or only A and B?** A and B are the issue as written.
   *(recommended: all four, in the order A, D, C, B)*
2. **Aardwolf's picture on the start screen?** It would ship inside the app, so
   it needs their agreement, like the name (`I10_APP_STORE_PROPOSAL.md` §4).
   *(recommended: our own icon there until they agree; B doesn't depend on it)*
3. **Put the keyboard down on arrival?** The pad then says "go north" by itself,
   but the controls cover part of the first room's text, as they do in every
   room. *(recommended: yes)*
4. **Hide the start-up notices on the Mac too?** *(recommended: iOS only for
   now; you may rely on seeing dinv's)*

## 8. What could regress, and how it's checked

- **Autologin**, because `new` goes through it. Tests: `new` is sent once; a drop
  during creation and a drop in play don't send it again; a saved login works as
  before.
- **A wrong button**, if a page is misread. Tests on every recorded page,
  including pages that should give none.
- **Passwords:** never in a recording, a log or the command history, whichever
  answer the save card gets.
- **Hiding too much:** a player's own typing mistake must still get its "I don't
  understand you".

I run the whole path in the Simulator on iPhone and iPad with the same replay,
plus the accessibility audit on the new screens. **What I can't prove without a
real login:** creating a character against the live game. That's one run by you,
or by me if you approve making a test character.

## 9. Seen on the way, not included

**Room descriptions wrap twice in play too.** The first room's text shows the
same scraps as the questions. Joining Aardwolf's broken lines would help every
iPhone player at every moment, but it touches triggers, tables and maps, so it
needs its own research. I'd open an issue for it.

## 10. Sources

- Recording `session-20261225-122951`; Simulator run of 2026-12-26, build
  41de3ef0, iPhone 17e and iPad on iOS 27.
- Apple: [Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding),
  [Onboarding for games](https://developer.apple.com/app-store/onboarding-for-games/)
- Nielsen Norman Group: [Mobile-app onboarding](https://www.nngroup.com/articles/mobile-app-onboarding/)
- Aardwolf: [How to play](https://www.aardwolf.com/play)
