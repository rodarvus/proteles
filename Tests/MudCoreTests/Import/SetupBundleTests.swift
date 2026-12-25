import Foundation
import GRDB
@testable import MudCore
import Testing

/// The setup file (I8, D-142): what travels, export, stage, install.
@Suite("SetupBundle")
struct SetupBundleTests {
    private let fileManager = FileManager.default

    private func temporaryFolder(_ name: String) throws -> URL {
        let url = fileManager.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, _ path: String, in home: URL) throws {
        let url = home.appendingPathComponent(path)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url)
    }

    private func read(_ path: String, in home: URL) -> String? {
        (try? Data(contentsOf: home.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// A WAL database with one row, left open with an uncheckpointed write,
    /// as a live one would be.
    private func makeDatabase(_ path: String, in home: URL, value: String) throws -> DatabaseQueue {
        let url = home.appendingPathComponent(path)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let queue = try DatabaseQueue(path: url.path)
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "CREATE TABLE t (v TEXT)")
            try db.execute(sql: "INSERT INTO t VALUES (?)", arguments: [value])
        }
        return queue
    }

    private func value(_ path: String, in home: URL) throws -> String? {
        let queue = try DatabaseQueue(path: home.appendingPathComponent(path).path)
        defer { try? queue.close() }
        return try queue.read { try String.fetchOne($0, sql: "SELECT v FROM t") }
    }

    private func worlds(_ names: [String]) throws -> String {
        let profiles = names.map { WorldProfile(name: $0, host: "aardmud.org", port: 4000) }
        return try String(decoding: JSONEncoder().encode(ProfileDocument(profiles: profiles)), as: UTF8.self)
    }

    @Test("The setup carries worlds, scripts, plugins, databases and saved state, and nothing per-device")
    func carried() {
        let carried = [
            "Settings/worlds.json", "Settings/plugin-library.json", "Settings/coreFeatures.json",
            "Scripts/scope.json", "Scripts/Alpha/triggers.json", "Scripts/_shared/aliases.json",
            "Scripts/Alpha/buttonBar.json",
            "Plugins/p/p.xml", "Plugins/p/data/Alpha/state.db", "Databases/Aardwolf.db", "Databases/SnDdb.db",
            "Databases/Alpha/dinv.db", "Databases/Alpha/Aardwolf-personal.db", "State/variables/W.json",
            "State/modules/W.json", "State/characters/alpha.json", "State/bigmaps.json",
            "MapImages/grass.png",
            "Settings/soundpack.json", "Settings/notification-rules.json",
            "Settings/notification-switches.json", "Sounds/tell.wav", "Sounds/saved/x.wav"
        ]
        let left = [
            "Settings/preferences.json", "Settings/speech.json", "Scripts/Alpha/keypad.json",
            "Databases/Alpha/dinv.backup-2026.db",
            "Databases/Alpha/dinv.db.bak-1",
            "Databases/Alpha/backup/dinv.db", "Databases/Backups/map/Aardwolf.db",
            "Databases/Aardwolf.db-wal",
            "Databases/leveldb.db", "Databases/Aardwolf-premigration-backup.db", "State/history/W.json",
            "State/chat.sqlite", "State/scrollback.sqlite", "State/variables/W.json.sb-1-ab",
            "Recordings/r.log",
            "Sounds/.hidden", "Backups/x.json", "Plugins/p/.DS_Store", "Scripts/../Settings/worlds.json"
        ]
        for path in carried {
            #expect(SetupBundle.isCarried(path), "\(path) should travel")
        }
        for path in left {
            #expect(!SetupBundle.isCarried(path), "\(path) should stay")
        }
    }

    @Test(
        "A setup exports and installs: a wholesale replace, kept as a backup, leaving the device's own files"
    )
    func roundTrip() throws {
        let mac = try temporaryFolder("mac")
        try write(worlds(["Aardwolf", "Test Port"]), "Settings/worlds.json", in: mac)
        try write("mac prefs", "Settings/preferences.json", in: mac)
        try write("mac triggers", "Scripts/alpha/triggers.json", in: mac)
        try write("mac buttons", "Scripts/alpha/buttonBar.json", in: mac)
        try write("<plugin/>", "Plugins/p/p.xml", in: mac)
        try write("{}", "State/variables/W.json", in: mac)
        try write("recording", "Recordings/r.log", in: mac)
        // Stray files at the top of the data home, as real ones have: they
        // must not stop the walk into the folders that travel.
        try write("", "SnDdb.db", in: mac)
        try write("png", "probe.png", in: mac)
        let map = try makeDatabase("Databases/Aardwolf.db", in: mac, value: "shared")
        let dinv = try makeDatabase("Databases/alpha/dinv.db", in: mac, value: "mac dinv")
        try write("old", "Databases/alpha/dinv.backup-1.db", in: mac)

        let archive = mac.appendingPathComponent("Setup.proteles")
        let manifest = try SetupBundle.export(from: mac, to: archive, now: Date(timeIntervalSince1970: 0))
        try map.close()
        try dinv.close()
        #expect(manifest.worlds == ["Aardwolf", "Test Port"])
        #expect(manifest.characters == ["alpha"])
        #expect(manifest.fileCount == 7)

        let device = try temporaryFolder("device")
        try write(worlds(["Old"]), "Settings/worlds.json", in: device)
        try write("device triggers", "Scripts/Alpha/triggers.json", in: device)
        try write("device buttons", "Scripts/Alpha/buttonBar.json", in: device)
        try write("device keypad", "Scripts/Alpha/keypad.json", in: device)
        try write("<old/>", "Plugins/old/old.xml", in: device)
        try write("device recording", "Recordings/d.log", in: device)
        try write("[]", "State/history/W.json", in: device)
        try makeDatabase("Databases/Alpha/dinv.db", in: device, value: "device dinv").close()

        let staged = try SetupBundle.stage(archive)
        defer { staged.discard() }
        #expect(staged.manifest == manifest)
        let installed = try SetupBundle.install(staged, into: device, now: Date(timeIntervalSince1970: 0))

        #expect(SetupBundle.worldNames(in: device) == ["Aardwolf", "Test Port"])
        #expect(read("Settings/preferences.json", in: device) == nil)
        #expect(try fileManager
            .contentsOfDirectory(atPath: device.appendingPathComponent("Scripts").path) == ["Alpha"])
        #expect(read("Scripts/Alpha/triggers.json", in: device) == "mac triggers")
        #expect(read("Scripts/Alpha/buttonBar.json", in: device) == "mac buttons")
        #expect(read("Scripts/Alpha/keypad.json", in: device) == "device keypad")
        #expect(try value("Databases/Aardwolf.db", in: device) == "shared")
        #expect(try value("Databases/Alpha/dinv.db", in: device) == "mac dinv")
        #expect(read("Plugins/p/p.xml", in: device) == "<plugin/>")
        #expect(read("Plugins/old/old.xml", in: device) == nil)
        #expect(read("Recordings/d.log", in: device) == "device recording")
        #expect(read("State/history/W.json", in: device) == "[]")
        #expect(read("Recordings/r.log", in: device) == nil)

        let backup = try #require(installed.backup)
        #expect(read("Scripts/Alpha/triggers.json", in: backup) == "device triggers")
        #expect(read("Plugins/old/old.xml", in: backup) == "<old/>")
        #expect(try value("Databases/Alpha/dinv.db", in: backup) == "device dinv")
    }

    @Test("A character goes into the device's folder for it, whatever its capitals")
    func destinationsMatchCapitals() throws {
        let device = try temporaryFolder("device")
        for folder in ["Scripts/DarkStar", "Databases/DarkStar", "Plugins/p/data/DarkStar"] {
            try fileManager.createDirectory(
                at: device.appendingPathComponent(folder),
                withIntermediateDirectories: true
            )
        }
        func destinations(_ path: String) -> [String] {
            SetupBundle.destinations(for: path, in: device, fileManager: fileManager)
        }
        #expect(destinations("Scripts/darkstar/triggers.json") == ["Scripts/DarkStar/triggers.json"])
        #expect(destinations("Databases/darkstar/dinv.db") == ["Databases/DarkStar/dinv.db"])
        #expect(destinations("Plugins/p/data/darkstar/x.db") == ["Plugins/p/data/DarkStar/x.db"])
        #expect(destinations("Scripts/NightOwl/triggers.json") == ["Scripts/NightOwl/triggers.json"])
        #expect(destinations("Scripts/_shared/aliases.json") == ["Scripts/_shared/aliases.json"])
    }

    /// An archive with `manifest` and the files `files` (path → contents)
    /// under its `home/`.
    private func craft(manifest: String, files: [String: String]) throws -> URL {
        let folder = try temporaryFolder("craft")
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        for (path, text) in files {
            try write(text, "home/\(path)", in: folder)
        }
        let archive = try temporaryFolder("crafted").appendingPathComponent("x.proteles")
        try BundleArchive.write(folder, to: archive)
        return archive
    }

    private func manifest(format: String = "proteles-setup", version: Int = 1) -> String {
        #"{"format":"\#(format)","version":\#(version),"exportedAt":"2026-12-15T00:00:00Z","#
            + #""worlds":[],"characters":[],"fileCount":0,"byteCount":0}"#
    }

    @Test("A file that isn't a setup, a newer one, or one holding anything else is refused")
    func refusals() throws {
        let worlds = ["Settings/worlds.json": "{}"]
        let notArchive = try temporaryFolder("bad").appendingPathComponent("x.proteles")
        try Data("nope".utf8).write(to: notArchive)
        #expect(throws: SetupBundle.BundleError.notASetupFile) { try SetupBundle.stage(notArchive) }
        #expect(throws: SetupBundle.BundleError.notASetupFile) {
            try SetupBundle.stage(self.craft(manifest: self.manifest(format: "protelesmap"), files: worlds))
        }
        let newer = SetupBundle.Manifest.currentVersion + 1
        #expect(throws: SetupBundle.BundleError.newerVersion(newer)) {
            try SetupBundle.stage(self.craft(manifest: self.manifest(version: newer), files: worlds))
        }
        #expect(throws: SetupBundle.BundleError.unexpected("Recordings/r.log")) {
            try SetupBundle.stage(self.craft(
                manifest: self.manifest(),
                files: worlds.merging(["Recordings/r.log": "x"]) { $1 }
            ))
        }
        #expect(throws: SetupBundle.BundleError.notADatabase("Databases/Aardwolf.db")) {
            try SetupBundle.stage(self.craft(
                manifest: self.manifest(),
                files: worlds.merging(["Databases/Aardwolf.db": "not sqlite"]) { $1 }
            ))
        }
    }
}
