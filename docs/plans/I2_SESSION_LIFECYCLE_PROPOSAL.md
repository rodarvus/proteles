# I2 — Session lifecycle: proposal

Status: **approved** 2026-12-10, all five questions as recommended (§9).
Issue #96.

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b (v0.9), verbatim:

> **I2 — Session lifecycle** (#96).
> scenePhase state machine, background grace, disconnect detection, fast
> reconnect + autologin + one-batch resume refill, "you were away" UX, local
> notification on disconnect, copyover safety re-verified on iOS.
> Starts with the first iPad install by development signing (D-135): the
> signing team goes in `apps/ProtelesApp_iOS/Signing.local.xcconfig`, and the
> first device build registers the App ID and the iPad.
> *Exit:* switching apps and returning feels sane on the iPad; nothing is lost.

And §2.2, the design it implements:

> Treat interruption as the normal case: a connection state machine tied to
> `scenePhase`; ~25s of background grace then clean handling; on foreground,
> instant reconnect + autologin + one-batch panel refill (the #42 machinery);
> honest "reconnected — you missed N minutes" UX; optional local notification on
> disconnect.

**My reading.** iOS gives an app about 30 seconds after it leaves the screen,
then suspends it, and may later kill it. I2 makes that ordinary: leaving and
coming back never strands the session or loses output, and when the link did
drop, you're told and put back in the game without retyping anything. The
iPad is where this gets tested, because the Simulator can't honestly
reproduce suspension timing or real network changes (D-117), so I2 opens by
putting the app on your iPad.

## 2. What I found

- **Reconnect already exists** (`SessionController+Reconnect`): on a remote
  close it retries with exponential backoff and replays the autologin plan.
  A user Disconnect or a clean `quit` suppresses it. This is the "fast
  reconnect + autologin" half, shared with macOS.
- **Resume after a relaunch already exists** (#42): a breadcrumb
  (`ResumeToken`) is refreshed every 60 s while connected; on launch, a fresh
  one (≤ 120 s old) reloads the last 400 lines of scrollback in one batch,
  adds a divider, and reconnects. It was built for Sparkle restarts, so a
  120 s window. iOS kills a suspended app after minutes or hours, so that
  window will almost never be fresh on iOS.
- **A gap in disconnect detection.** `NetworkConnection` ignores
  Network.framework's `.waiting` state once a connection is established. When
  the network goes away (Wi-Fi drops, airplane mode), a live connection can sit
  in `.waiting` indefinitely: no error, no close, so the session believes it's
  connected and reconnect never starts. Likely on a moving phone; possible on
  the Mac too. Structural only: I have no recording of it.
- **Keychain while locked.** Passwords are stored with the default
  accessibility (readable only while the device is unlocked). A reconnect
  while the screen is locked would fail to read the password. The design
  below avoids reconnecting in the background, so this needs no change.
- **Notifications** are off by default (`notificationsEnabled = false`) and the
  iOS app has no settings screen yet, so nothing has asked for permission.
- **Reference clients.** MUDRammer (iOS, abandoned) scheduled an iOS 9-era
  "your session will time out" notification. Blink (GPL, study only) takes the
  background grace with a timer capped below the remaining time, then
  suspends cleanly and rebinds on return. Neither holds a socket in the
  background; neither has a reconnect story as complete as ours.

## 3. What changes

### A. The first iPad install (D-135; first, before any code)

- You connect the iPad by cable (or same-network pairing), turn on Developer
  Mode on it, and trust the Mac.
- I build Release for the device with automatic signing, letting Xcode
  register the App ID `com.proteles.ProtelesApp` and your iPad in your
  developer account (`-allowProvisioningUpdates
  -allowProvisioningDeviceRegistration`). **This changes your Apple account, so
  it waits for your yes (Q1).**
- Install: either I install with `xcrun devicectl device install app`, or you
  press Run in Xcode. Launching it on the iPad is yours either way.
- First run on the iPad is the I1 app as it stands (13 pt font), so we learn
  early if anything about the real device differs from the Simulator.

### B. A pure lifecycle state machine (MudAppCore)

`SessionLifecycle`, a value type that decides; the iOS app applies its
decisions. Inputs: scene phase (active / inactive / background), connection
state, and the time. Outputs: actions such as begin/end background grace,
probe the link, reconnect, notify, show the away banner, write a transcript
note. Pure, so every path is unit-tested with a fake clock, no device needed
(the plan's §5 testing approach). macOS doesn't use it.

What it does:

1. **Leaving the app** (active → background) while connected: start a
   background task, so the session keeps running normally for iOS's grace
   (about 30 s): output, triggers, recording all continue. Refresh the resume
   breadcrumb. Transcript note: `lifecycle: backgrounded`.
2. **The link drops during grace:** no reconnect while backgrounded (it would
   need the Keychain with the screen possibly locked, and reconnecting into a
   session nobody is looking at helps no one). Instead, post a local
   notification "Disconnected from Aardwolf" (if allowed, Q4) and remember to
   reconnect on return.
3. **Grace runs out:** see Q2. Recommended: end the background task and let
   iOS suspend us with the socket still open. If the server and network keep
   it, everything the game sent while you were away is waiting in the socket
   when you return, and it renders as one burst. Nothing lost.
4. **Coming back** (background → active):
   - If the link is known dead: reconnect at once (autologin replays).
   - Otherwise, **probe** it: send GMCP `request group`, the same request
     the client already sends routinely mid-game (invisible; in the
     2026-12-09 18:44 recording the `group` reply arrived 0.2 s later), and
     wait for any incoming bytes. None
     within 15 s, or a socket error: treat it as dead and reconnect. This
     catches the silent death a long suspension causes (NAT timeout, network
     change).
   - Show the away banner (E) and write a transcript note with the away time
     and the outcome (held / reconnected).
5. **inactive** (Control Center, the app switcher, a notification banner):
   nothing. It isn't leaving.

### C. Disconnect detection: `.waiting` after connect (MudCore, shared)

`NetworkConnection` treats `.waiting` on an established connection as the
link going down: it ends the byte stream, so the existing remote-close path
runs and reconnect starts (backoff, so a network that's still down just
retries). This changes macOS too: a Mac that loses its network would now
reconnect instead of sitting "connected" forever. I think that's right on
both platforms; say if you want it iOS-only. A seam so it can be tested
without a network (today `NetworkConnection` is the untested
Network.framework wrapper; the test drives the state handler directly).

### D. Resume after iOS kills the app

The one-batch refill is the existing #42 path. Two iOS-only adjustments:

- The breadcrumb is written when leaving the app (B.1), so it's at most a
  few seconds old at suspension rather than up to 60.
- How old a breadcrumb may be and still resume is Q3. Whatever the window,
  relaunching after a kill restores the last scrollback in one batch so the
  screen isn't empty; the window only decides whether it also reconnects by
  itself.

### E. "You were away" UX

A banner at the top of the session screen when you return after more than a
few seconds, using the resume banner's existing style, gone after a few
seconds or on your first command:

- "Back after 12 min — connection held"
- "Back after 2 h — reconnected" (or "— reconnecting…" while it runs)
- "Disconnected while away — reconnected"

No line is added to the game output (Q5).

### F. Local notification on disconnect

Only when the link drops while you're out of the app (B.2), never in front of
you. One notification per drop, no sound beyond the system default, tapping
it opens the app (which then reconnects). Permission is Q4.

### G. Copyover safety, re-verified on iOS

- Server-side copyover (MCCP restart, GMCP renegotiation): the existing
  MudCore tests already run in the iOS gate; I'll name them in the handover.
  The probe (B.4) counts any incoming byte as alive and waits 15 s, so
  returning mid-copyover doesn't misread the pause as a dead link. I'll check
  a copyover recording for how long Aardwolf goes quiet.
- Client-side copyover (#42): the script below kills the app from the app
  switcher and relaunches it.

## 4. What does not change

- **macOS:** only C (`.waiting` handling) reaches it. The lifecycle machine,
  grace, probe, banner and notification are iOS-only.
- **No background mode, no keep-alive hacks** (VoIP, location, audio): §1.3's
  hard constraint stands. The session-holding proxy remains the later phase.
- **No reconnect while backgrounded**, so no Keychain accessibility change.
- **Not in I2:** output-view work (I3), settings screens (a notifications
  toggle lands with the settings UI later; Q4 covers the interim), the iPad
  layout (I5), TestFlight (the store step).

## 5. Options considered

- **Grace expiry: hold the socket (recommended) vs close it cleanly.**
  Closing gives a predictable "always reconnect after 30 s", but loses
  everything the game sends while you're away, and leaves your character
  link-dead in the game every time you glance at another app. Holding costs
  nothing when it fails (the probe catches it) and loses nothing when it
  works.
- **Reconnect in the background during grace vs on return
  (recommended).** In-background reconnect would need the Keychain readable
  while locked (a weaker accessibility class for your password) and buys
  little: you aren't looking.
- **Probe with GMCP `request group` (recommended) vs telnet `IAC NOP` vs a
  blank line.** NOP draws no reply, so it can't prove the link alive; a blank
  line prints a prompt in your output. `request group` is invisible, already
  sent routinely, and answered at once.
- **Where the state machine lives: MudAppCore (recommended) vs the app
  target.** In MudAppCore it runs in the iOS gate's tests; in the app target
  it can't be unit-tested.

## 6. Impact and risks

- **Performance:** nothing per line. The probe is one packet on return.
- **Behaviour change on macOS:** C, as above.
- **Risk: Aardwolf's idle timeout** may disconnect a long-suspended session
  (no anti-idle NOPs while suspended). The probe finds that on return and
  reconnects. Expected, not a bug.
- **Risk: background task misuse.** iOS kills apps that overrun their grace.
  The machine ends the task before the deadline (Blink's pattern: a timer
  below the remaining time).

## 7. Verification and test script

- **Gates:** the four macOS gates; the iOS gate with the new
  `SessionLifecycle` tests (every transition, with a fake clock) and the
  `.waiting` test; the iOS app build; the accessibility audit.
- **I check in the Simulator:** background/foreground transitions and the
  banner (Simulator suspension isn't faithful, so not timing).
- **Your script, on the iPad:**
  1. Connect, play a moment.
  2. Switch to another app for ~10 s, come back: same session, no reconnect,
     output that arrived meanwhile is there.
  3. Leave for 5 min (lock the iPad), come back: banner says held or
     reconnected; no lost commands; the game where you left it.
  4. While away, turn on airplane mode for a minute, turn it off, come back:
     a notification told you it dropped; on return it reconnects with
     autologin.
  5. In the foreground, toggle Wi-Fi off and on: it notices and reconnects
     (C).
  6. Kill the app from the app switcher while connected, relaunch: last
     scrollback is back in one go, then it reconnects (per Q3).
  7. Disconnect on purpose, leave and return: nothing reconnects by itself.

## 8. Order of work

1. This proposal approved.
2. A: the iPad install, before code (so the device is ready when the code
   is).
3. C (MudCore `.waiting`) as its own commit, with its test.
4. B + D + E + F as one commit, with the lifecycle tests.
5. I verify in the Simulator; you run the script on the iPad; commits after
   your OK; close #96.

## 9. Questions (answered 2026-12-10: all as recommended)

1. **The iPad install (A):** may Xcode register the App ID
   `com.proteles.ProtelesApp` and your iPad in your developer account? And
   should I install it with `devicectl`, or will you press Run in Xcode?
2. **Grace expiry (B.3):** hold the socket and let iOS suspend us
   (recommended), or close it cleanly?
3. **Relaunch after iOS kills the app (D):** reconnect by itself if you were
   connected in the last 24 hours (recommended), always, or never (tap
   Reconnect)? Scrollback comes back in every case.
4. **Notification permission (F):** ask the first time you leave the app
   while connected (recommended), or not at all until a settings screen
   exists?
5. **Away UX (E):** banner only (recommended), or also a marker line in the
   output where you left?

**Answers:** 1. yes: Xcode registers the App ID and the iPad; I install
with `devicectl`, you launch. 2. hold the socket at grace expiry. 3.
reconnect by itself within 24 hours. 4. ask for notification permission
the first time you leave the app while connected. 5. banner only.
