# I0b — the app shell: proposal

Status: **approved 2026-12-09, as amended by D-134** (see §8). Issue #94.
TestFlight and the store moved out of I0b to their own step before I8, so §3 E
and the TestFlight parts of §5–§7 are superseded; development signing
replaces them (§3 E′).

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b (v0.7), verbatim:

> **I0b — the app-shell slice, deferred until I1 needs it** (#94). App target,
> `ProtelesPaths` abstraction, TestFlight pipeline (certificates, App Store
> Connect record, internal tester), named and versioned per D-132.
> It also moves the session glue iOS needs out of the macOS app target:
> the session wiring in `ContentView`, resume, `NotificationController`,
> the cue and speech controllers, and the completion caches, with no
> change in behaviour on macOS (D-131). Deliberately *not* built during
> the S-arc: it has no consumer until I1 and would only rot. *Exit:* an installable
> "empty shell" build on the user's devices.

Plan §3 item 4 gives the `ProtelesPaths` part its shape: "platform-appropriate
base directory + Files.app exposure (`LSSupportsOpeningDocumentsInPlace`/
`UIFileSharingEnabled`) so the 'inspectable data folder' spirit survives the
sandbox". D-132 fixes the name (Proteles), the bundle ID
(`com.proteles.ProtelesApp`, to be confirmed when the iOS app is registered)
and the versioning (one marketing version, separate build numbers). The #87
first-use flow, which the plan puts at this boundary, has already landed
(2566e0ae).

My reading: I0b is five pieces of work. Four are code. One is mostly yours,
in Apple's portals. Its exit is a TestFlight build that installs on your
iPhone and iPad and opens. It doesn't connect, which is I1.

## 2. What I found

- **MudUI almost builds for iOS already.** An iOS Simulator build of the
  `MudUI` scheme fails on four distinct errors:
  - two files that lack a MudCore import under iOS (`CommandInputView+Fallback.swift`);
  - `PluginDownloader`, which is macOS-only but is called unguarded (`PluginsModel.swift:352`);
  - `onExitCommand`, a macOS-only modifier (`ScriptsView+ButtonsTab.swift:124`).

  The compiler stops at the first failing batch, so there may be more behind
  them, but the shape is clear: MudUI's 107 files are mostly cross-platform
  already, with 26 using `#if os(macOS)`. This matters because I1 reuses
  `WorldsModel`, `ScriptsModel` and `ChatModel`, which live in MudUI.
- **The session glue is about 1,000 lines spread across the app target.**
  - `ProtelesApp.init` builds the session, the Lua engine, persistence and
    resume, registers the 14 native plugins and wires save-on-quit.
  - `ContentView`'s body runs about 30 `.task` loops. Roughly half push
    preferences into the session and half drain session streams: GMCP state,
    sound cues, speech, notifications, button commands, S&D and Consider models.
  - Resume is `ProtelesApp+Resume.swift` and `ContentView+Resume.swift`.
  - The three controllers (`NotificationController`, `CuePlayerController`,
    `SpeechController`) and two caches (`ItemCompletionCache`,
    `PluginCommandCache`).
- **The macOS dependencies in that glue are few and well defined:**
  - `NSApp.isActive`, in the notification and speech focus checks;
  - VoiceOver: `NSWorkspace.isVoiceOverEnabled`, and announcements via
    `NSAccessibility.post`;
  - `NSSound(named:)`, for the cue player's system-alert fallback, which reads
    `/System/Library/Sounds` (not on iOS);
  - `AppDelegate.onTerminate`, for save-on-quit;
  - the native-plugin providers (dialogs, clipboard, the miniwindow menu).

  Everything else is Foundation, AVFoundation, UserNotifications and MudCore,
  all of which exist on iOS.
- **`ProtelesPaths` already resolves on iOS:** `.documentDirectory` is the
  app container's `Documents/`. So the abstraction is small: pick the base,
  and expose it in Files.

## 3. What changes

### A. MudUI builds for iOS (macOS behaviour unchanged)

- Gate the macOS-only pieces that are called unguarded, and add the missing imports.
- Add MudUI (not MudUITests, four of which use AppKit) to the build in the
  `MudCore-iOS` scheme, so CI catches the next macOS-only slip.
- Views stay where they are. Nothing iOS-specific is added to MudUI here.

### B. The session glue moves to a new target, `MudAppCore`

This is a new SwiftPM target (MudCore + MudUI) for what both app targets wire
around a session:

- **`AppSession`** (`@MainActor`): builds the `SessionController`, the
  `ScriptEngine`, scrollback and chat persistence and resume. It registers the
  native plugins and owns the models built from the session (worlds, chat,
  scripts, plugins, map, actionable state). Platform pieces come in as
  parameters: the dialog, clipboard and miniwindow-menu providers, and a
  "save now" hook that macOS calls from `AppDelegate` (and iOS will call on
  backgrounding, in I2).
- **The controllers and caches move as they are**, with the platform calls
  behind a small `#if os(macOS)`/`#else` seam:
  - App-active check: `NSApp.isActive`, or on iOS `UIApplication…applicationState == .active`.
  - VoiceOver announcements: `NSAccessibility.post`, or on iOS `UIAccessibility.post(.announcement)`.
  - Is VoiceOver on: `NSWorkspace`, or on iOS `UIAccessibility.isVoiceOverRunning`.
  - System-alert fallback for a missing cue file: `NSSound`, or **none on iOS**
    (there is no `/System/Library/Sounds`; the bundled default sounds still play).
- **The stream and preference wiring** becomes a view modifier,
  `.sessionWiring(appSession)`. It holds the same `@AppStorage` keys and the
  same `.task` loops, attached at the same place in `ContentView`. Keeping
  them as SwiftUI tasks on the same view keeps their start and cancel timing
  exactly as today; moving them into an object would change both.
- **Resume**: the launch-time restore (`resumeOnLaunch`, `wireResumeClear`) moves into
  `AppSession`, and the connect-time breadcrumb writer into the modifier. The
  banner view stays per platform.
- **macOS keeps** everything macOS-only: the dock, panels and detached windows,
  menus, the Sparkle updater, the theme's `NSApp.appearance`, the find bar,
  NSOpenPanel/NSAlert imports, MetricKit and the Format-menu delegate.
- **Tests** (`MudAppCoreTests`, in the iOS scheme too):
  - the controllers' pure parts, moved with them (rate mapping, voice
    resolution, cue resolution, notification suppression with an injected
    app-active state);
  - `AppSession` constructs and registers its plugins.

### C. `ProtelesPaths` on iOS

- **The base on iOS is the container's `Documents/` itself**, not
  `Documents/Proteles/`. Files would otherwise show Proteles ▸ Proteles ▸ Plugins.
  macOS is unchanged. Everything below the base has the same layout on both:
  Plugins, Databases, Settings, Recordings, State and the rest.
- **The iOS app sets `UIFileSharingEnabled` and
  `LSSupportsOpeningDocumentsInPlace`**, so the folder shows in Files under On
  My iPhone ▸ Proteles. That's also how a recording gets off the phone for me
  to read, which matters from I1 on.

### D. The iOS app target, `apps/ProtelesApp_iOS/`

- An XcodeGen `project.yml`, like the macOS one:
  - universal (iPhone and iPad), iOS 26;
  - App Sandbox and outgoing network only, with no Sparkle, MetricKit or `Process`;
  - named Proteles, bundle ID `com.proteles.ProtelesApp`;
  - marketing version 0.9.0, build 1 (D-132).
- **The shell** builds an `AppSession` exactly as macOS does, then shows one
  plain screen: the version and build, whether the Lua runtime started, how
  many native plugins registered, and where the data folder is. It has no
  world list and doesn't connect. I recommend this over a bare placeholder:
  for the price of one screen, it proves on your actual device that MudCore,
  Lua, GRDB, sqlite and the bundled resources load and run inside the sandbox,
  before I1 depends on them.
- **CI**: one job builds the iOS app for the simulator with signing off.

### E. The TestFlight pipeline (superseded: moved to the store step before I8, D-134)

**Your part, in Apple's portals (I can't create these):**

1. **Developer portal:** check whether an App ID `com.proteles.ProtelesApp`
   already exists, and register it if not. Explicit App IDs serve both
   platforms, which is the confirmation D-132(2) asked for. If the portal
   refuses the shared ID, that decision comes back to you before anything is
   uploaded.
2. **App Store Connect:** create the iOS app record, named "Proteles".
   **Store names are unique across the whole App Store**, so "Proteles" may
   already be taken. If it is, D-132(1)'s note applies: the name is
   per-version metadata, so a placeholder such as "Proteles MUD" works for
   now. That's your call when you see it.
3. **TestFlight:** add yourself as an internal tester.
4. **For scripted uploads only** (see option E2): create an App Store
   Connect API key and keep it on the release machine, like the notary profile.

**My part:**

- `scripts/ios-testflight.sh`, the counterpart of `release.sh`:
  1. a clean Release archive;
  2. export with `method app-store-connect` and `destination upload`, using
     `-allowProvisioningUpdates` so Xcode manages the distribution certificate and profile;
  3. abort unless the build number is above the last one uploaded.
- `docs/IOS_TESTFLIGHT.md` with the one-time setup above.
- The iOS build number lives in its `project.yml` and is bumped before each
  upload, like macOS.

### E′. Development signing (replaces E, D-134; amended by D-135)

> **D-135:** only the inert hook lands in I0b: a tracked `Signing.xcconfig`
> that includes the git-ignored `Signing.local.xcconfig` if it exists (its
> comment replaces the separate example file). The first iPad install, and
> the App ID registration it triggers, move to I2. I0b exits on the
> Simulator.

- The iOS project reads the signing team from a git-ignored local config
  (`apps/ProtelesApp_iOS/Signing.local.xcconfig`), with a checked-in
  `Signing.example.xcconfig` to copy. Without it, Simulator builds still work,
  since they need no signing.
- Testing runs mostly in the Simulator. iPad installs use Xcode or
  `devicectl`, after a one-time setup on the user's side: Xcode signed into
  the developer account, the iPad paired, and Developer Mode on.
- Xcode registers the App ID `com.proteles.ProtelesApp` on the first device
  build, which settles D-132 (2).

## 4. What does not change

- **No change in behaviour on macOS.** The glue move is code motion plus a
  platform seam. Every `@AppStorage` key, task, stream and timing stays the same.
- **No iOS UI beyond the shell screen:** no world list, connection,
  output view or input, which are I1.
- **No new MudCore behaviour.** No `MudOutputView_iOS` (I1 and I3), no session
  lifecycle (I2).
- **No macOS release just for this.** The macOS side rides the next one, with #87.

## 5. Options and trade-offs

- **Where the glue goes:**
  - **(a) A new `MudAppCore` target (recommended).** It has its own tests, is
    in the iOS gate, and keeps MudUI as "views and their models".
  - (b) Into MudUI. One fewer target, but MudUI becomes a mix of views and app
    services (AVFoundation, UserNotifications, persistence).
  - (c) A shared source folder compiled into both app targets. The simplest
    change, but neither `swift test` nor the iOS gate covers it. Rejected for that reason.
- **The iOS data folder:** `Documents/` (recommended, as in C) or
  `Documents/Proteles/`. The second gives an identical tree on both platforms,
  at the cost of a doubled folder in Files.
- **The shell:**
  - **the diagnostic screen over a real `AppSession` (recommended)**;
  - or a bare placeholder, which is cheaper but proves only that the app installs.
- **How uploads authenticate:**
  - **(E1) Xcode's signed-in account (recommended to start).** No new
    secret; it works from your Mac once Xcode is signed in.
  - (E2) An App Store Connect API key. Needed only if uploads ever run
    unattended, as in CI; it can be added later without changing the script's shape.

## 6. Impact

- **Behaviour:** none intended on macOS. iOS gets a new installable app.
- **What could regress on macOS:** the glue move touches launch, resume,
  notifications, cues, speech, completion and save-on-quit. A missed `.task`, a
  changed start order, or a preference no longer pushed would show as a
  feature quietly off.
  - **Mitigation:** the modifier keeps the tasks as they are, and the diff is
    reviewable as a move.
  - **But:** this needs your live check on macOS before commit:
    1. relaunch-resume;
    2. a tell banner;
    3. a soundpack cue;
    4. TTS;
    5. `wear` completion;
    6. quit while connected, then check that `ldb` state survived.
- **Performance:** no per-line code changes. The one per-line consumer (the
  Tab-completion word buffer) moves unchanged, and the per-GMCP model update
  moves unchanged. I propose no A/B for this. Say if you'd like the
  session-line bench run against a same-day control anyway.
- **CI time:** the iOS job grows by MudUI, MudAppCore and the app build.

## 7. Order of work

1. **A, then B, each committed after your macOS check:** MudUI on iOS, then the glue move.
2. **C and D together:** the iOS target, the paths and the shell. I verify it
   in the Simulator myself; it's your check on a device after E.
3. **E′:** the signing hook only. *Exit (D-135, amending D-134):* the shell
   runs in the Simulator. The first iPad install moves to I2.

## 8. Questions

1. Is the glue's destination the new `MudAppCore` target?
2. Is the iOS data folder `Documents/` itself?
3. Is the shell the diagnostic screen over a real `AppSession`?
4. Do uploads go through Xcode's signed-in account for now (E1)?

**Answers (2026-12-09):** 1, 2 and 3 approved as recommended. Question 4 is
moot: uploads moved to the store step before I8 (D-134).
