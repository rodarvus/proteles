# I9 — audio on iOS — proposal

Status: approved 2026-12-25 ("Build it all"), all three questions as
recommended. Decision: D-149.

## 1. Scope, as written

From `IOS_PORT_PLAN.md` §4b and #103, verbatim:

> - **I9 — Audio, iOS-native** (#103).
>   *Re-scoped again by D-120 — the accessibility half is deferred (§1.6).* What
>   remains is `AVAudioSession` citizenship: interruptions (calls, other apps),
>   the silent switch, `.mixWithOthers`, and honoring VoiceOver's system Audio
>   Ducking when it is active. App Intents for discrete actions (D-119 tier 2) if
>   they earn their keep.
>   *Exit:* sounds behave like a good iOS citizen — nothing is lost to an
>   interruption, and Proteles never fights another app for the audio session.

## 2. What is there today

The sound code is shared with the Mac and runs on iOS: the session's cues
reach `CuePlayerController`, and speech reaches `SpeechController`. But the
plan assumed sounds that play and need manners. They mostly don't play.

| On iOS today | Why |
|---|---|
| **No built-in sound plays** | The 66 bundled files are only in the Mac app. The iOS app has none, so a cue finds no file and stays silent. |
| **No sound control** | Event sounds are off until enabled (as on the Mac), and the only way is to type `spmute`. |
| **No notifications** | They're off by default, and iOS has no screen to turn them on. The iPad recording of 2026-12-25 shows 13 of 13 "skipped (notifications disabled)". |
| **A notification's Default sound is silent** | It means the Mac's alert sound, which the player skips on iOS. |
| **A cue would stop your music** | Nothing sets the audio session's category. The system default, `soloAmbient`, "will interrupt any other audio sessions which are also nonmixable" (Apple). |
| **The setup file leaves sound behind** | `soundpack.json`, `notification-rules.json` and the `Sounds` folder don't travel. |

A bug in the shared player shows up here too: it counts a sound as playing
before it knows it started. If iOS refuses (during a call, say), that sound
holds one of the five slots until newer sounds push it out.

How sound is used on the Mac: event sounds are switched off, and the sound in
use is the Default one on notifications. The last 150 sessions posted 347.

## 3. Proposal

### A. Manners (the phase as written)

1. **Category `ambient`,** set once at launch. Apple: "audio from other apps
   mixes with your audio. Screen locking and the Silent switch … silence your
   audio." That is `.mixWithOthers` and the silent switch in one setting.
2. **Interruptions** (a call, Siri, an alarm): what is playing stops, its
   slots are freed, and the next sound after it plays normally. Sounds that
   came due during the interruption are **not** replayed: a tell's chime a
   minute late is misleading, and the text is in the output. This is how I
   read "nothing is lost to an interruption": sound comes back by itself.
   iOS 27 replaced the interruption notification with a new pair, so both are
   handled (the app runs on iOS 26 and later).
3. **Audio service restarts** (rare, but documented): players are dropped and
   the category set again.
4. **The slot bug** is fixed for both platforms.
5. **VoiceOver ducking** is done by iOS to apps that mix. Nothing to build; it
   gets a check with VoiceOver on.
6. **Speech** keeps working as it does and follows the same rules, since it
   uses the app's session. No new speech behaviour (D-126).
7. **Transcript notes** (`sound:` played, no file, dropped, interrupted), so a
   recording can show what happened. Today it shows nothing about sound.

### B. Something to have manners about

8. **The built-in sounds ship in the iOS app** (2.1 MB, CC0).
9. **A notification's Default sound is iOS's own,** attached to the banner. It
   follows Silent Mode, Focus and the volume the player set for iOS. A rule
   naming a Mac system sound gets the same.
10. **A Settings sheet** in the ⋯ menu, with two sections:

```
Settings                                   ✕
  SOUNDS
  Play event sounds                     ( ○)
  Volume                      ─────●───
  Categories  ›     caps and a preview of each
  NOTIFICATIONS
  Notifications                         ( ○)
    Tells                               (● )
    When my name is mentioned           (● )
    Rules  ›        text to look for
    Also while I'm using Proteles       (● )
```

   The category list with previews and the rules editor are the Mac's, shared.
   "Also while I'm using Proteles" starts **on**: iOS stops the connection soon
   after you leave the app, so off would mean almost no notifications.
11. **The setup file carries sound:** `soundpack.json`, the notification rules
    and switches, and the `Sounds` folder. A folder of custom sounds adds its
    own size (7.7 MB in the one I looked at).

### Not included

- **App Intents.** They don't earn their keep yet. "Connect to a world" saves
  one tap, and "read my vitals" needs a live connection, which iOS has ended
  by the time you would ask Siri.
- **Playing in the background.** Apps that play silence to stay connected are
  rejected by App Review, and it would fight other apps for audio.
- **Speech settings on iOS**, and anything else in the deferred
  accessibility half.
- **The rest of the Mac's Settings** (output, recording, themes). The sheet is
  where they would go later.
- On the Mac, only the slot fix, the transcript notes, and the larger setup
  file change.

## 4. Choices

| Choice | Proposed | Instead |
|---|---|---|
| Silent Mode | Silences Proteles (`ambient`) | `playback` ignores it. Right for a music app; for a game it's the behaviour people complain about |
| Music while a sound plays | Carries on at full volume | Duck it for each sound. In a fight the music would pump up and down |
| Part B | In this phase | A alone is a small, correct change that nobody could hear |
| Default notification sound | iOS's own | A bundled file. It would ignore the player's own choice of volume and Focus |

## 5. What could regress

- Mac cue playback, through the slot fix. The governor's tests cover it, with
  new ones for a sound that fails to start.
- A setup file from the new Mac app won't open in an older iOS build, which
  refuses files it doesn't expect. Both ends update together today.
- No per-line work is added. The transcript note costs one line per cue.

## 6. How it is checked

- **Tests:** slots after a failed start, an interruption and a service
  restart; which files the setup carries; a rule's sound resolving on iOS.
- **Simulator, by me:** the category in force, sounds found and started (from
  the notes), the sheet and its accessibility audit, a notification banner,
  and a setup file round trip.
- **iPad, by the user**, since only ears can tell:
  1. Play music, then a preview: the music carries on.
  2. Turn on Silent Mode: previews go quiet.
  3. Let a timer ring while playing, dismiss it: the next sound plays.
  4. Get a tell: banner and sound.

## 7. Questions

1. **Part B in this phase?** *(recommended: yes)*
2. **Sounds due during a call are dropped, not replayed?** *(recommended:
   dropped)*
3. **App Intents left out?** *(recommended: yes)*
