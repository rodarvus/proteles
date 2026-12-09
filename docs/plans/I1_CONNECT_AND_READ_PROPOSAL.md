# I1 — Connect & read: proposal

Status: **approved** 2026-12-09, all four questions as recommended (§9).
Issue #95. Also covers
the two design constraints that must precede `MudOutputView_iOS`: the
per-line accessibility tree (#105, D-120) and the announcement-queue seam
(#106, D-122).

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b (v0.9), verbatim:

> **I1 — Connect & read (iPhone-first)** (#95).
> World list (reusing `WorldsModel`), telnet via `NetworkConnection`, Keychain
> autologin, a first-milestone `MudOutputView_iOS` on `MudOutputCore`
> (append-only, ANSI-styled, bounded), a plain text field to send commands. Crude by design.
> *Exit:* log in and play a real session, ugly but correct.

And from §4, the hard constraints:

> **Before `MudOutputView_iOS`:** it exposes a per-line accessibility element
> tree from its first commit (D-120, #105), and the announcement-queue seam
> is designed first (D-122, #106).

**My reading.** I1 turns the diagnostic shell into a client you can play
Aardwolf on, in the iPhone Simulator (D-135: I1 runs there; the iPad starts at
I2). Pick a world, connect, auto-login, read coloured output, type commands.
Nothing more: no history or completion (I4), no scroll anchoring, selection
or links (I3), no HUD or panels (I5), no backgrounding (I2). "Ugly but
correct" means every line arrives, in order, in the right colours, and every
command reaches the game unaltered.

D-131's "external TestFlight round follows this phase" is superseded by
D-134 (the round moved before I8).

## 2. What I found

Most of I1 already exists and builds for iOS since I0b:

- **The session stack:** `AppSession` + `SessionWiring` (MudAppCore) start
  Lua, the 14 native plugins, recordings, resume and the GMCP model; proven
  in the Simulator by the shell.
- **Worlds:** `ConnectionManagerView` (MudUI) is a `NavigationSplitView`
  list + `WorldEditorView` form over `WorldsModel`. Both compile for iOS;
  on iPhone a split view collapses to a push list.
- **Connect + autologin:** `session.connect(to:autologin:)` with
  `worlds.autologinPlan(for:)`, the same call the macOS Worlds window makes.
  Passwords come from `KeychainStore` (generic-password items; nothing
  macOS-specific). `SessionLiveState.resumeOrAutoconnect` covers autoconnect
  and relaunch-resume.
- **Rendering:** `MudOutputCore` has the platform-neutral half:
  `AttributedStringBuilder` (fonts as `UIFont` on iOS), `RenderedDocument`
  (renders into an `NSTextStorage`, batched eviction, per-line
  `renderedLineSpans`) and `OutputFeed` (drains `ScrollbackStore` events,
  one frame per 16 ms).
- **Input:** on iOS `CommandInputView` falls back to `CommandField`, a plain
  `TextField` that submits and clears. As it stands it autocapitalises and
  autocorrects (`North`, `kill` → `kilt`), and loses focus on submit, so the
  keyboard drops after every command.
- **Notifications** default to off (`notificationsEnabled = false`), so the
  first launch shows no permission prompt.
- **Recordings** go to the app's `Documents/Recordings/`. In the Simulator
  that is a folder on the Mac, so I read a session's `.log` exactly as I do
  on macOS.

## 3. What changes

### A. `MudOutputView_iOS`, a new SwiftPM target (plan §3 item 2)

- A UIKit view over `MudOutputCore`: a TextKit 2 `UITextView` subclass,
  read-only, fed by `OutputFeed` from `session.scrollbackStore`, rendering
  through `RenderedDocument` into its text storage. A small coordinator
  mirrors the macOS `RenderCoordinator`'s attach/drain/apply loop, minus
  everything I3 owns.
- **Append-only, ANSI-styled, bounded:** new lines append; eviction follows
  the scrollback limit through `RenderedDocument`; the view follows the
  bottom. If you scroll up, it does not yet hold your place (I3).
- **Wrapping:** lines wrap at the view's width. An 80-column Aardwolf line is
  wider than an iPhone at any readable size, so maps and tables will wrap.
  That is the "ugly" part; pinch-to-size and layout are I3/I5.
- **Font:** the system monospaced font at 11 pt on iPhone, 13 pt on iPad
  (macOS's default). No setting yet.
- **Colours:** the default palette, background included. Themes come later.
- A SwiftUI wrapper (`UIViewRepresentable`) for the app.
- **Building on macOS:** SwiftPM can't exclude a target per platform, so
  every source in the target sits inside `#if os(iOS)` and compiles to
  nothing on macOS. `swift build` stays green; the target builds and tests
  in the `MudCore-iOS` scheme, which gains it.

### B. The per-line accessibility tree (#105, D-120)

- The text view stops being one opaque element. It returns
  `accessibilityElements`: one `UIAccessibilityElement` per rendered line, in
  stream order, label = the line's plain text, frame = the line's layout
  rect, computed when VoiceOver asks.
- The list is derived from `RenderedDocument.renderedLineSpans`, so it
  follows eviction for free and stays bounded.
- **Cost when VoiceOver is off: none.** The elements are built lazily on the
  accessibility query and cached until the next mutation; the render loop
  never touches them.
- **Tests (in the iOS gate):** lines appear as elements in order, with the
  right labels; after eviction the element count matches the retained lines.

### C. The announcement-queue seam (#106, D-122): design only

D-122 asks for the seam to be designed, not implemented, before the view is
architected; #106's done-when is an approved design. The design:

- **`Announcement`** (MudCore, value type): text, priority (`normal`,
  `high` interrupts), and an optional source tag.
- **`AnnouncementChannel`** (protocol, MudAppCore beside `PlatformApp`):
  `func deliver(_: Announcement) async -> AnnouncementOutcome`, where the
  outcome is `spoken`, `interrupted`, `failed`, or `unconfirmed`. An
  implementation returns only when the platform says the announcement
  finished, or gives up.
- **`AnnouncementQueue`** (MudCore, pure): holds pending announcements and
  runs send → confirm → next over a channel; `high` jumps the queue and
  interrupts; retries a `failed` one a bounded number of times. Pure, so it
  is unit-testable without a screen reader.
- **Platforms:** iOS implements the channel closed-loop with
  `UIAccessibility.post(.announcement)` and
  `announcementDidFinishNotification` (`wasSuccessful` drives the retry).
  macOS can only be open-loop: it posts via `PlatformApp.announce` and
  returns `unconfirmed` at once (no public closed-loop API, plan §1.4).
- **Where it plugs in:** `SpeechController.announceViaVoiceOver` is today's
  only announcer; it would enqueue instead of posting. The output view
  provides nothing to the seam and needs nothing from it, so it can adopt it
  later without reshaping: the seam lives beside `PlatformApp`, not in the
  view.
- **Not built in I1:** no code, per D-122 and #106. Approving this section
  closes #106.

### D. The iOS app: from shell to client

- **Disconnected:** the world list (`ConnectionManagerView`), reused as is.
  Connect makes the world active, loads its scripts and connects with its
  autologin plan, the same steps the macOS Worlds window runs.
- **Connected:** a session screen: the output view filling the space, the
  command field pinned above the keyboard, and a toolbar with the world
  name, the connection state, Disconnect and Worlds.
- **Wiring:** the screen applies `.sessionWiring(...)` exactly as macOS's
  `ContentView` does, and launches through `resumeOrAutoconnect`, so
  autoconnect and relaunch-resume work as on the Mac.
- **The shell's facts** (version, build, commit, data folder, Lua, plugin
  count) move to a small Diagnostics sheet off the toolbar: still handy for
  matching a recording's `build:` line to a binary.
- **Labels as built** (D-120's convention): the toolbar buttons, the
  command field and the output view get accessibility labels in their
  first commit.

### E. The command field on iOS

In `CommandInputView+Fallback.swift` (the iOS-only path; macOS untouched):
no autocapitalisation, no autocorrection, no smart punctuation, a Send
return key, and focus kept after submit so the keyboard stays up. Empty
submit still sends a bare Enter (the game uses it for prompts). History,
completion and the accessory row are I4.

### F. A UI accessibility audit (#105)

#105 asks that "`performAccessibilityAudit` smoke tests come with the iOS
views". A UI-test target in the iOS project launches the app in the
Simulator, opens the world list and a disconnected session screen, and
runs the audit on each. It needs no network. It runs locally with the iOS
gate and in CI's iOS job (Q3).

## 4. What does not change

- **macOS:** no behaviour change. The only shared edits are the new target
  (empty on macOS), the scheme, and the iOS branch of the command field.
- **No new MudCore behaviour** beyond what A–B need; the announcement seam
  is design only.
- **Not in I1:** history/completion/accessory bar (I4); scroll anchoring,
  selection, copy, links, pinch, find (I3); HUD, chat, panels, layouts (I5);
  backgrounding, reconnect UX, Keychain access while locked (I2); themes and
  font settings; the iPad (I2).

## 5. Options considered

- **Output view: one `UITextView` (recommended) vs one cell per line**
  (`UICollectionView`/`List`). Cells give a per-line accessibility tree for
  free, but cross-line selection and copy (I3) become very hard, variable
  height text cells under a combat burst cost more, and it diverges from
  the TextKit design the macOS view and `MudOutputCore` share. The text
  view with explicit per-line elements keeps one architecture.
- **Where the view lives: its own SwiftPM target (recommended, the plan's
  shape) vs inside the app target.** In the app target it can't be tested
  by the iOS gate or reused by a later iPad layout without moving it again.
- **World list: reuse `ConnectionManagerView` (recommended) vs a new iOS
  list.** Reuse is the plan's "reusing `WorldsModel`"; a phone-shaped list
  belongs with the design north-star before I4/I5 (#109).

## 6. Impact and risks

- **Performance:** this is a per-line path, so CLAUDE.md wants a
  measurement plan first. My proposal: **no performance claims in I1.**
  The view reuses `OutputFeed`'s 16 ms coalescing and `RenderedDocument`'s
  batched eviction, both measured on macOS; the accessibility tree costs
  nothing unless VoiceOver asks. The Simulator runs on the Mac's CPU, so it
  can't measure phone performance anyway; I3's exit measures on the iPad
  (D-117). See Q2.
- **Wrapping** will make wide output (maps, `score`, tables) hard to read
  on iPhone. Expected for I1.
- **Recordings:** every Simulator session writes the usual `.log`/`.jsonl`,
  which I read directly, so live-test feedback works as on macOS.

## 7. Verification and the test script

- **Gates:** the four macOS gates; the iOS gate (now including
  `MudOutputView_iOS` and its tests); the iOS app build; the UI audit test.
- **I check in the Simulator myself:** the world list, connecting to the
  test port, output arriving in colour, a command reaching the game (from the
  recording).
- **Your script (iPhone 18 Pro Simulator, Mac keyboard):**
  1. Launch: the world list shows your Aardwolf world.
  2. Edit it: character name + password (Keychain), autoconnect on.
  3. Connect: autologin completes, you're in the game.
  4. Play a few minutes: move, `look`, a fight, `score`, a channel.
     Colours right? Every line there? Commands sent exactly as typed?
  5. A long burst (`help` on a big topic, a fight): no missing lines.
  6. Disconnect, reconnect from Worlds.
  7. Quit the app in the Simulator while connected and relaunch: it
     resumes and reconnects.

## 8. Order of work

1. This proposal approved; #106 closed by §3 C.
2. A + B (+ their tests) as one commit, with the scheme change.
3. D + E + F as one commit.
4. I verify in the Simulator; you run the script; one commit per piece
   after your OK; close #95 and #105.

## 9. Questions (answered 2026-12-09: all as recommended)

1. **The seam (§3 C):** approve the design as written, closing #106?
2. **Performance (§6):** agree to no performance measurement in I1, with I3
   measuring on the iPad?
3. **The UI audit (§3 F):** run it in CI's iOS job too, or locally only for
   now? CI is the safer net; it adds an app launch to the job.
4. **Fonts (§3 A):** 11 pt on iPhone, 13 pt on iPad, fixed for now. OK?
