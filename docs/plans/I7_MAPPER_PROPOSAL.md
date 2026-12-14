# I7 — the mapper on iOS: proposal

Status: **approved** 2026-12-14, all questions as recommended (§9, D-140). Issue #101. Designed
against [`docs/DESIGN_IOS.md`](../DESIGN_IOS.md) and the peek model (D-139).

## 1. Scope, quoted

From `docs/plans/IOS_PORT_PLAN.md` §4b, verbatim:

> **I7 — Mapper** (#101).
> Canvas map on touch (pan/zoom/tap-to-walk), texture cache via
> `CGImage`/`UIImage`, mapper command surface; **first cut of the iCloud/Files
> DB import** (shared `Aardwolf.db` + per-character overlay, D-111) so the real
> map arrives from the Mac. *Exit:* goto/walkto from the device works live on
> the user's own map.

Added by D-139: Aardwolf's text map arrives here too, as a peek. The plan
also leaves one open question to this phase (§6 ⚖︎ 1): how the databases
travel, an iCloud Drive app folder or CloudKit, with AirDrop/Files as the
fallback.

**My reading.** I7 puts your map on the iPad: the graphical map and the text
map as peeks, a way to walk there from the map, and a way to bring the map
you've built on the Mac across, so `mapper goto` works on the device from the
first session.

## 2. What I found

- **The mapper already runs on iOS.** `ScriptsModel.load` builds it on both
  platforms over `Documents/Databases/Aardwolf.db`, creating an empty map if
  there's none. Typed `mapper …` commands go through the same dispatch as on
  the Mac. Today the iOS map is empty and fills only from play.
- **The map views compile for iOS.** Everything under `MudUI/Map/` builds for
  iOS (the `MudCore-iOS` scheme builds MudUI), and `AppSession` already makes
  both models (`map`, `asciiMap`). Nothing shows them.
  - Macintosh-only parts: `MapTextureCache` (`NSImage`), and the import and
    reset dialogs (`NSOpenPanel`, `NSAlert`).
  - Mouse-shaped parts that compile but don't work on touch: hover (the info
    bar), the right-click menu (it keys off the hovered room, so on touch it
    only ever shows the empty-space version), `.help` tooltips, and 28-point
    toolbar buttons.
  - Already touch-ready: drag to pan, pinch to zoom, and a tap that sends
    `mapper goto <uid>`.
- **Nothing gets the map off the Mac.** No export, no copy-out of the
  databases (the only safe copy is the migration backup's `VACUUM INTO`), no
  iCloud entitlement on either app, and nothing reloads when the database file
  changes. Replacing `Aardwolf.db` under a running session would leave the
  mapper writing to the old file and risk a stale `-wal` replaying onto the
  new one.
- **The iOS `Documents` folder is already visible in Files**
  (`UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`), and a
  document picker needs no entitlement.
- **Two iOS gaps in the mapper itself:** the `mapper portal` level-lock prompt
  answers 0 because iOS has no dialog provider, and the D-111 migration prompt
  has no listener on iOS. A map exported from the Mac after its split arrives
  already split, so the second doesn't bite.

## 3. What changes

### A. Bringing the map across (the Mac and iOS)
- **The Mac: File ▸ Export Map for iPhone and iPad…** writes one file,
  `<name>.protelesmap`: an Apple Archive of `Aardwolf.db` and every character's
  `Aardwolf-personal.db`, each written with `VACUUM INTO` (a closed, consistent
  copy, safe while the Mac app is playing), plus a small manifest (format
  version, when, which characters). A macOS release.
- **iOS: Import Map…** in the ⋯ menu, via the document picker; and "Open in
  Proteles" for a `.protelesmap` that arrives by AirDrop or Files. It:
  1. checks the manifest and each file's SQLite header;
  2. requires the session to be disconnected (it offers to disconnect), so no
     mapper holds the old file;
  3. backs up the current databases beside them, deletes their `-wal` and
     `-shm`, then moves the new ones in;
  4. reloads the mapper (the same rebuild a reconnect does).
- Pure parts in MudCore/MudAppCore with tests: the manifest, the archive
  layout, the swap (shared with the existing `DatabaseImporter`).

### B. The maps as peeks
- **Map** (graphical): `MapPanelView` in a peek card, compact and tall like
  Channels.
  - **Tap a room** selects it and shows a bar on the card with its name, area,
    exits and note, and **Go** (`mapper goto`). Walking needs that second tap
    (§9 Q2).
  - **Long-press a room**: a menu with Go, Walk (`walkto`, no portals), Where,
    and Note.
  - Pinch to zoom and drag to pan, as now. A recenter button, and the toggles
    (other areas, area exits, textures) in the card's menu.
  - Pans follow your room as you move, as on the Mac.
- **Text map**: `MapView` in a peek card that fits its content, like Group.
- **Textures:** `MapTextureCache` moves from `NSImage` to `CGImage`, shared by
  both platforms; the iOS app bundles the default textures; your own images
  can go in `Documents/MapImages` through Files.
- The rail grows to five buttons on both devices (§9 Q3).

### C. Small mapper gaps
- An iOS dialog provider (a SwiftUI alert), so `mapper portal`'s level-lock
  prompt asks instead of answering 0.

## 4. What does not change

- The mapper itself: its database, pathfinding, commands and GMCP handling.
- The Mac's map panel, apart from the shared texture cache.
- No iCloud in I7 (§9 Q1): no entitlements, no provisioning changes, no Mac
  signing changes.
- No S&D, dinv or plugin databases: that bundle is I8's, and this archive
  format is built to grow into it.
- No map editing on the device beyond notes (no custom exits, no portals UI).
- Empty Map Database stays a Mac command.

## 5. Options considered

- **iCloud Drive app folder now** — not in I7 (§9 Q1). It needs iCloud
  entitlements on both apps and a provisioning profile for the Mac app, which
  changes how the Mac is signed and released. AirDrop/Files works today with
  no Apple account plumbing and is the plan's own fallback.
- **Loose `.db` files instead of one archive** — rejected: every character's
  overlay is called `Aardwolf-personal.db`, so loose files lose which is whose,
  and a folder doesn't survive AirDrop to an iPad as a folder. Apple Archive is
  a system framework on both platforms, so there's no unzip to write.
- **Copying the files by hand in Finder** — rejected: while the Mac app runs,
  `Aardwolf.db` has a live `-wal`, and a plain copy can be inconsistent.
  `VACUUM INTO` gives a closed file.
- **Merging into the iOS map instead of replacing it** —
  `MapperStore.importIncremental` exists and is platform-neutral. Replace is
  simpler and matches "bring the Mac's map across"; merge could come later if
  you map on both devices.
- **A tap that walks at once, as on the Mac** — §9 Q2.

## 6. Impact

- **Per GMCP packet:** the map redraws on each `room.info`, once per move.
  On a speedwalk that's many redraws in a row, so it gets a light check (§7).
- **A macOS release** for the export command.
- **Replacing the iOS map** loses anything mapped only on the iPad; the import
  says so and keeps the backup.
- **What could regress:** the Mac's map textures, through the shared cache.

## 7. Verification

- Unit tests: the manifest, the archive round trip, the swap (sidecars
  removed, backup kept, a bad header refused).
- The export on the Mac, the import in the iPad Simulator from that file, then
  `mapper goto` to a room only the Mac had mapped, against a server (the fake
  MUD gains a few rooms with real uids from your map).
- Simulator checks: both peeks; select, Go, the long-press menu; textures; a
  small window.
- The accessibility audits for both cards.
- **A light performance check:** a speedwalk of about 30 rooms with the map
  peek open, reading the recording's slow frames and stalls. Not the deferred
  A/B (#119).
- **The exit, by you:** export your map on the Mac, AirDrop it to the iPad,
  import, and `goto` somewhere live.

## 8. Order of work

1. The archive format, export and import core, with tests.
2. The Mac export command (and a macOS release when you're ready).
3. The iOS import (picker, Open in, the swap and reload).
4. The shared texture cache.
5. The map and text map peeks, selection, Go and the long-press menu.
6. The iOS dialog provider.
7. Docs, audits, the light check, an install for your sitting.

## 9. Questions (answered 2026-12-14: all as recommended)

1. **How the map travels in I7:** a `.protelesmap` file exported on the Mac and
   AirDropped or opened through Files *(recommended: works today, no signing
   or iCloud changes, and it's the plan's own fallback; it settles plan §6 ⚖︎ 1
   for now)*, with an iCloud Drive folder considered in I8 when the bundle
   grows to S&D and plugins? Or iCloud now?
2. **Tapping a room:** select it and show Go *(recommended: a mis-tap on a
   touch screen shouldn't start a walk, DESIGN_IOS §3.3)*, or walk at once as
   the Mac's click does?
3. **The text map and the graphical map:** two peeks on the rail *(recommended:
   they size differently, the text map fits its content and the graphical map
   wants room)*, or one Map peek with a switch between them?
4. **The graphical map's width on iPad:** wider than other cards, up to about
   600 points *(recommended: a map benefits most from room, and it still
   opens beside the rail)*, or the same 420 as the rest?
