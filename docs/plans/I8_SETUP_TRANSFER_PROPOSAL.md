# I8 — Scripting, plugins & Mac transfer: proposal

Status: **shape approved 2026-12-15** (D-142), #102. The file-level detail in
§3–§5 follows from the approved shape; anything marked *call* is a detail
decided here that can still change cheaply.

## 1. Scope, verbatim (IOS_PORT_PLAN.md §4b)

> **I8 — Scripting, plugins & Mac transfer** (#102). Scripts editors (portable
> forms) sized to each device; bundled native ports + dinv/leveldb verified on
> iOS; S&D per the ⚖︎ decision; Files-based plugin import with in-app source
> viewing; the full "Bring over from Mac" bundle over the iCloud-first
> mechanism (§2.4): profiles, scripts, plugin state, user plugins, S&D/dinv
> DBs. *Exit:* the user's real Mac setup runs on the iPad.

The reading agreed with the user: the whole Mac setup comes to the iPad in
one go and runs there; the device then views and adjusts scripts and
switches plugins on and off. Authoring stays on the Mac.

## 2. What already holds (surveyed 2026-12-15)

- Triggers, aliases, timers, the Lua runtime and the 14 native plugins run on
  iOS (MudCore, no platform guards). dinv and leveldb load on the iPad: the
  2026-12-15 iPad recording shows dinv's command fences and "[LevelDB]
  Loaded".
- S&D's host has no platform guard: it loads whenever its files are in
  `Plugins/search-and-destroy/` (`SearchAndDestroyAssets`). Only the Mac's
  installer (download + `ditto`) is Mac-only.
- The script editors (`Sources/MudUI/Scripts/`) compile for iOS (MudUI builds
  in the `MudCore-iOS` gate) but nothing on iOS opens them; their layout is
  Mac-shaped (split views, `.help`, a `Table` for variables).
- User plugins are found through the registry (`Settings/plugin-library.json`),
  not by scanning `Plugins/`; `PluginsModel.add(sources:)` takes local URLs
  and has no platform guard; its URL download is disabled on iOS.
- `MapBundle` (I7) already exports closed SQLite copies into an Apple Archive,
  stages, validates and installs with a backup.

## 3. The decisions (D-142)

1. **One file carries the setup.** The Mac's *File ▸ Export for iPhone and
   iPad…* writes one file; the device opens it from AirDrop or Files (or ⋯ ▸
   Import from Mac…), shows what it holds, and replaces its setup, keeping a
   backup. This settles plan §6 ⚖︎ 1 for now: no iCloud. iCloud needs
   entitlements on both apps, which the Mac's self-signed development builds
   can't carry; it is account plumbing of the kind D-141 deferred, so it waits
   for I10 at the earliest.
2. **S&D travels in the file** as the plugin folder it already is on the Mac,
   with `SnDdb.db`. No installer or download on iOS. This settles §6 ⚖︎ 2 for
   now; the App Store posture is I10's (D-141).
3. **Plugins on the device: enable and disable, and add one from Files.** A
   plugin folder or a single `.xml` picked in Files goes through the existing
   registry (`PluginsModel.add(sources:)`). No zip (iOS has no unzip built in),
   no editing, **no source viewer**: the viewer served App Store review, which
   D-141 moved to I10.
4. **The editors: the Mac's screens, brought to iOS** as sheets from the ⋯
   menu, for **triggers, aliases, timers and macros** (macros fire from a
   hardware keyboard on iOS), with the per-kind *Shared across characters*
   switch. **Buttons** stay with the tray's own editor (I4/I5). **Keypad** is
   out (the movement pad, D-137). **Variables** get no screen: the user's own
   are one variable a plugin wrote; plugin variables travel and work without
   one.
5. **Order:** the transfer and the setup running come first (the exit);
   the editors and the plugin list second.

## 4. The setup file

### 4.1 Format

- Extension `.proteles`, type `com.proteles.setup` (*call*), exported by the
  Mac app and opened by the iOS app (`CFBundleDocumentTypes`, as I7).
- An Apple Archive whose paths **mirror the data home** (`ProtelesPaths.home`),
  plus `manifest.json`: format, version, export time, the characters, the
  worlds' names, and a per-section byte count.
- SQLite files are **closed copies** (`VACUUM INTO`), safe while the Mac is
  connected; everything else is copied as is.
- It **replaces `.protelesmap`** (I7), which never shipped in a Mac release:
  the map is one section of the setup. `MapBundle`'s staging, validation and
  backup code generalises into `SetupBundle`.

### 4.2 What travels

| Section | Paths | Notes |
|---|---|---|
| Worlds | `Settings/worlds.json` | without passwords (§4.4) |
| Plugin registry | `Settings/plugin-library.json` | which plugins exist and which are on per world |
| Built-in features | `Settings/coreFeatures.json`, `Settings/themes.json` | |
| Scripts | `Scripts/**` except `keypad.json` | triggers, aliases, timers, macros, buttons, `scope.json`, `_shared/`; on import the macros become buttons (D-143) |
| Plugins | `Plugins/**` | code and `data/<character>/`; S&D included |
| Map | `Databases/Aardwolf.db`, `Databases/<character>/Aardwolf-personal.db` | as I7 |
| S&D data | `Databases/SnDdb.db` | |
| Character databases | `Databases/<character>/<name>.db` | only plain `<name>.db` files at the folder's top level: dinv, leveldb, plugin databases; not `*.backup-*.db`, `*.bak*`, `backup/`, `backups/` |
| Saved state | `State/variables/*.json`, `State/modules/*.json`, `State/plugins/*.json`, `State/characters/*.json`, `State/bigmaps.json` | world-keyed files match because `worlds.json` keeps the worlds' IDs |
| Map images | `MapImages/**` | custom textures |

### 4.3 What stays behind

Recordings, logs, diagnostics, scrollback, chat history, the device's command
history (`State/history/`, iOS-only), `Backups/` and old
database backups (gigabytes, device-local); `Settings/preferences.json` and
`notification-rules.json` (the Mac's own preferences); `Sounds/` (I9); **the
keypad** (iOS has the movement pad); **passwords**. *(The button bar was
per-device here until D-143: buttons now travel, and macros become buttons.)*

### 4.4 Passwords

Passwords stay in the Mac's Keychain; a file the user AirDrops should not
carry them. After an import the device's world list marks the worlds whose
autologin has no password, and the world editor asks for it once.

### 4.5 Installing

- Disconnects first (as I7), then moves every path the file replaces into
  `Backups/setup-<time>/` (keeping their relative paths) and copies the
  staged files in: **a wholesale replace**, worlds included, no merge.
- Character folders match **regardless of capitals** (`ProtelesPaths.characterFolder`):
  a file's `darkstar/` goes into the device's `DarkStar/`. `ScriptStore`'s
  character folder starts using the same matching (today it builds
  `Scripts/<character>` directly).
- Then reloads in place: the worlds, the plugin registry and the mapper; the
  app returns to the world list rather than reconnecting, since the active
  world may have changed.

## 5. The device side

- **Import:** ⋯ ▸ *Import from Mac…* (replacing *Import Map…*) and Open in
  from AirDrop/Files; a confirmation that lists the worlds, characters and
  sizes; the outcome alert names the backup.
- **Scripts** (second half): one sheet with Triggers, Aliases, Timers and
  Macros, using the Mac's tabs and editors. iPhone gets list → detail (the
  split views collapse); fixes for what doesn't fit, under the accessibility
  audit.
- **Plugins** (second half): the library list with the on/off switch per
  world, and *Add from Files…* (folder or `.xml`).

## 6. What does not change

The Mac's behaviour, except that its export carries the whole setup (and the
map-only export goes); no iCloud; no App Store work; no URL plugin downloads
on iOS; no plugin editing or source viewing on iOS; no new scripting
features; the button tray's editor.

## 7. Risks

- **Size.** The user's setup is a few hundred MB before compression (one
  leveldb database is 169 MB). Export and import run off the main thread
  with progress; AirDrop handles it.
- **Plugins that assume macOS** (paths, `io.popen`, shell calls) surface only
  when they run on the iPad. The exit sitting is where they show; each
  becomes an issue, not a blocker for the transfer itself.
- **Per-world state keyed by world ID** depends on `worlds.json` travelling
  with it; the wholesale replace keeps them consistent.

## 8. Exit test

1. On the Mac: *File ▸ Export for iPhone and iPad…*
2. AirDrop to the iPad; open in Proteles; Replace.
3. Enter the password once in the world editor.
4. Connect: triggers and aliases fire; dinv, leveldb, S&D and the user
   plugins load; S&D's `xcp` and `go` walk on the imported map.
