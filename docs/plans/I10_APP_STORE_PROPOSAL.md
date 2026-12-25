# I10 — the App Store — proposal

Status: approved 2026-12-25, with the answers in §8. Decision: D-150. Stage A
is built (2026-12-25), but for publishing the two pages in `docs/site/`.

## 1. Scope, as written

From `IOS_PORT_PLAN.md` §4b, verbatim:

> - **I10 — App Store release engineering** (#104).
>   Store presence first (moved here by D-141 from before I8): the App Store
>   Connect record and store-name check, distribution signing, an upload
>   script, the privacy manifest, internal then external TestFlight. Then the
>   review posture for the Lua surface (reviewer notes, 4.7 index if needed,
>   fallback bundled-only build), screenshots per device class, privacy label,
>   launch.
>   *Exit:* Proteles on the App Store.

Two earlier decisions bear on it:

- **D-141** says App Store work makes sense "only once the iOS app is
  essentially complete, or at least feature-compatible with macOS". The iOS
  app still lacks Lenses (#100, on hold), the Help, Marketplace and Levels
  views, and most of the Mac's Settings. So this proposal separates getting
  ready, which can start now, from launching, which you time (§3, Q1).
- **D-142** left S&D's store answer, and the plugin source viewer, to this
  phase (§5).

## 2. What I found

**Scripting is less of a risk than the plan assumed.** MudForge is on the App
Store with a "Lua plugin engine" and a "plugin system" in its description,
last updated 2026-12-12. Veilrunner, Mud Portal and MudMonster also ship with
scripting. That is precedent, not a guarantee.

**Downloaded code is what the rules single out.** Guideline 2.5.2 says apps may
not "download, install, or execute code which introduces or changes features".
Two things in Proteles touch it:

- The bundled leveling database has `ldb update`, which fetches its own new
  version from GitHub. On iOS it can't work, because the app's own files are
  read-only. From the code, it would still print "Updated".
- S&D and other imported plugins can carry update commands of their own, and
  those can write to the plugin's folder. dinv's was already removed.

**The name looks free.** An App Store search finds no "Proteles". Only creating
the record settles it.

**The signing certificate is already on this Mac**, and the current Xcode is
new enough for uploads.

**Missing from the app today:**

| Missing | Why it matters |
|---|---|
| Privacy manifest | App Store Connect refuses uploads without one |
| Privacy policy, on the web and linked in the app | Required |
| Support page with a contact address | Required, and part of the rules on player chat |
| Third-party licences shown in the app | Several of the licences ask for it |
| Any limit on recordings | Every session is recorded, and iOS has no switch. This Mac holds 1,446 recordings, 22.7 GB |
| Normal-level performance logging | iOS builds run the full measurement mode, meant for development |

**No iPhone has ever run Proteles.** Everything on iPhone so far is the
Simulator (D-117).

## 3. The plan, in four stages

Each stage ends with something you can judge, and none starts the next by
itself.

### A. Make the app ready (no Apple account work)

1. **Privacy manifest.** No tracking, no data collected, and the three
   system features that need a stated reason: the app's own settings
   (`CA92.1`), dates of its own files (`C617.1`), and elapsed time (`35F9.1`).
2. **An About page** in ⋯ › Settings and on the world list, replacing the
   Diagnostics button there: version, privacy policy, support, licences,
   "Other players" (item 4), and today's diagnostics.
3. **Recordings in Settings:** a switch, the space they use, and Delete All.
   Off for App Store players until they turn it on; on in builds before 1.0.
   The newest 30 are kept, up to 500 MB. They are left out of device backups.
   The Mac doesn't change.
4. **"Other players":** how to ignore someone, turn a channel off and report
   abuse. Apple requires this of apps with chat, and Aardwolf provides it. I
   take the commands from the game's own help, not from memory.
5. **No code downloads on iOS** (§5).
6. **Normal logging level** for store builds.
7. **A fresh-install pass**, as a player with no Mac: connect, create a
   character, play, with an empty map and no S&D. Apple requires the app to
   work without another app, and we have only ever tested with your setup.
   *Done as far as the name prompt, 2026-12-25.* It found that login questions
   weren't shown (#126, fixed by D-151) and that the first minute on an
   iPhone needs design (#127).

### B. TestFlight for you

8. **You:** create the App Store Connect record and an upload key, and accept
   Apple's agreements. I give you the exact steps.
9. **`scripts/release-ios.sh`:** checks the build number has gone up, archives,
   signs, checks the manifest and version, and uploads. It never submits for
   review. The key stays outside the repository.
10. **You install from TestFlight** instead of a cable. Builds last 90 days.
    We export a setup file first, in case replacing the development build
    loses the iPad's data.

### C. TestFlight for other players

11. **Apple reviews the first outside build.** This is where we learn what
    review thinks of the scripting, before the launch depends on it.
12. **iPhone owners play it.** Launch waits for at least one full session on a
    real iPhone, with its recording read.
13. **The fallback build:** one build setting that hides adding plugins from
    Files and skips plugins in a setup file, leaving only what ships in the
    app. Built and tested here, used only if review refuses the rest.

### D. Launch

14. **The listing:** description, keywords, Games › Role Playing (settles
    #125), age rating, and the privacy label.
15. **Screenshots** for iPhone and the 13-inch iPad, taken in the Simulator
    from a made-up scene, so no real player's name or chat appears.
16. **Reviewer notes:** what a MUD is, how to log in, what the scripts can and
    can't do, that nothing is downloaded, and how chat is moderated.
17. **You press Submit, and Release.**

## 4. What needs Aardwolf's agreement

**Apple's reviewer needs to log in.** Aardwolf's rules say "only the original
creator of a character should log in that character", so we can't hand over one
of ours. The reviewer creates their own instead, following steps in the
reviewer notes, and no rule is broken. If Apple insists on a ready-made login,
we ask Lasher for one.

**The name and text.** Apple can ask for proof that an app may use another
service and its name. The listing would say "a client for Aardwolf", marked
unofficial, with room text in the screenshots. The user writes to Lasher just
before the first submission.

Testers are no concern of Aardwolf's: they join with their Apple accounts, and
Aardwolf never sees those.

## 5. Scripts and plugins in the store version

| Piece | Proposed |
|---|---|
| dinv, the leveling database, native ports | Ship in the app, as now |
| S&D | Not included and not offered for download. It comes in your setup file or from Files, as now (D-142). It has no licence, so bundling needs Crowley's permission |
| Adding a plugin from Files | Stays |
| Plugins updating themselves | **Off on iOS.** `ldb update` goes from the iOS app, and scripts can't overwrite plugin files (`.xml`, `.lua`) in the Plugins folder. You update a plugin by importing it again |
| Web requests from plugins | Stay. They fetch data, which is allowed |
| Source viewer | **Left out unless review asks.** The Files app already shows every imported plugin's source |
| Index of plugins (4.7) | Not needed: Proteles offers none |

The write block has a limit: a plugin could still fetch text and run it from
memory. That would be the plugin's doing, not a feature Proteles offers.
Before building it, I check that none of your plugins save data under those
file types.

## 6. Things to know before deciding

- **Your legal name will be public.** Apple shows an individual account's legal
  name as the seller. The only alternative is an organisation account, which
  needs a registered legal entity; Apple refuses trade names. (Q2)
- **EU sellers** declare whether they are a trader. A free hobby app is
  unlikely to be one, and non-traders publish no address. That declaration is
  yours to make.
- **Age rating:** chat between players and constant fantasy violence point to
  about 13+. Similar apps range from 4+ to 17+. You answer the questions about
  Aardwolf's content; I prepare them.
- **Privacy label:** I read Apple's definition as "Data Not Collected".
  Recordings stay on the device, and what you type goes to the game you chose.
  The one doubtful point is whether Apple counts the game server as our
  partner.
- **US age laws:** Texas's is in force and Utah's developer duties start in May
  2027. What a free app must do is still shifting, so I check again before
  stage D.

## 7. Not included, regressions, checks

**Not included:** Lenses, iCloud sync, payments, the Mac App Store (D-05), more
of the Mac's Settings, Help, Marketplace and Levels views.

**What could regress:**

- Imported plugins that rewrite their own files stop doing so on iOS.
- Older recordings on the iPad are deleted beyond the limit. I copy yours off
  first.
- Quieter logging means less detail when chasing a performance problem. The
  full mode stays available in Diagnostics.

**Checks:** tests for the recording limit, the write block and the fallback
build; the privacy manifest compared with what the built app really uses; the
accessibility audit on the new pages; the fresh-install pass in the Simulator
on iPhone and iPad. On your iPad: one TestFlight install over your real setup.

## 8. Questions, answered 2026-12-25

1. **Start with A and B, and decide on C and D after?** All four are decided
   now, and the launch doesn't wait for Lenses.
2. **The seller's legal name?** Acceptable. It can change if Aardwolf's staff
   ever make their own version.
3. **Launch as 1.0 with the Mac's 1.0?** Yes.
4. **No self-updating plugins on iOS, and no source viewer unless asked?** Yes.
5. **Recordings?** Off for App Store players until they turn it on, limited by
   number and size. On in test builds until there is more feedback.

**And the Mac App Store?** Not for 1.0 (D-05 stands). It would need the app
sandbox, which Proteles runs without today, so the folder in Documents and
importing from MUSHclient would have to work differently. Sparkle and the
plugin and S&D downloads would go. That makes a second Mac version to maintain,
with fewer features than the download. In stage B the iOS app is also kept off
the Mac App Store, where Apple would otherwise offer it to Macs by default.

## 9. Sources

- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/):
  1.2, 2.1, 2.2, 2.5.2, 4.2.3, 4.7, 5.1.1, 5.2
- [Privacy manifest reasons](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api),
  [privacy label definitions](https://developer.apple.com/app-store/app-privacy-details/),
  [enrolment and seller name](https://developer.apple.com/programs/enroll/),
  [EU trader status](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/),
  [upload requirements](https://developer.apple.com/news/upcoming-requirements/),
  [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
- [MudForge on the App Store](https://apps.apple.com/us/app/mudforge/id6758458444)
- [Aardwolf's rules on characters](https://aardwolf.com/wiki/index.php/Help/Policies2)
- [US state age laws](https://www.wiley.law/alert-Key-Developments-With-State-App-Store-Accountability-Acts-as-Texas-Act-Takes-Effect)

Section 5 of the guidelines, the TestFlight limits and the screenshot sizes
were read through a summary, so I check them against the live pages before
relying on exact wording.
