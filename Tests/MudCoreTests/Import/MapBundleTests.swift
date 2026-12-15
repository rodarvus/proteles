import Foundation
import GRDB
@testable import MudCore
import Testing

/// The `.protelesmap` file (I7, D-140): export, stage, install.
@Suite("MapBundle")
struct MapBundleTests {
    private let fileManager = FileManager.default

    private func temporaryFolder(_ name: String) throws -> URL {
        let url = fileManager.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A small SQLite database in WAL mode with one row, left open with an
    /// uncheckpointed write, as a live mapper's would be.
    private func makeDatabase(_ url: URL, value: String) throws -> DatabaseQueue {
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

    /// A manifest's JSON, as the exporter writes it.
    private func manifest(version: Int, characters: String) -> String {
        #"{"format":"protelesmap","version":\#(version),"exportedAt":"2026-12-14T00:00:00Z","#
            + #""characters":\#(characters)}"#
    }

    private func value(in url: URL) throws -> String? {
        let queue = try DatabaseQueue(path: url.path)
        defer { try? queue.close() }
        return try queue.read { try String.fetchOne($0, sql: "SELECT v FROM t") }
    }

    @Test(
        "A map exports, stages and installs: the shared map, every character's personal map, and a manifest"
    )
    func roundTrip() throws {
        let mac = try temporaryFolder("mac")
        let live = try makeDatabase(mac.appendingPathComponent("Aardwolf.db"), value: "shared")
        let alpha = try makeDatabase(mac.appendingPathComponent("Alpha/Aardwolf-personal.db"), value: "alpha")
        let beta = try makeDatabase(mac.appendingPathComponent("Beta/Aardwolf-personal.db"), value: "beta")
        try fileManager.createDirectory(
            at: mac.appendingPathComponent("Gamma"),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: mac.appendingPathComponent("Backups/map-old"),
            withIntermediateDirectories: true
        )

        let archive = mac.appendingPathComponent("Map.protelesmap")
        let manifest = try MapBundle.export(from: mac, to: archive, now: Date(timeIntervalSince1970: 0))
        #expect(manifest.characters == ["Alpha", "Beta"])
        try live.close()
        try alpha.close()
        try beta.close()

        let staged = try MapBundle.stage(archive)
        defer { staged.discard() }
        #expect(staged.manifest == manifest)

        let device = try temporaryFolder("device")
        let installed = try MapBundle.install(staged, into: device)
        #expect(installed.backup == nil)
        #expect(try value(in: device.appendingPathComponent("Aardwolf.db")) == "shared")
        #expect(try value(in: device.appendingPathComponent("Alpha/Aardwolf-personal.db")) == "alpha")
        #expect(try value(in: device.appendingPathComponent("Beta/Aardwolf-personal.db")) == "beta")
    }

    @Test(
        "Installing backs up the replaced files and their sidecars, and keeps others' maps"
    )
    func installReplaces() throws {
        let mac = try temporaryFolder("mac")
        let source = try makeDatabase(mac.appendingPathComponent("Aardwolf.db"), value: "new")
        let archive = mac.appendingPathComponent("Map.protelesmap")
        try MapBundle.export(from: mac, to: archive)
        try source.close()

        let device = try temporaryFolder("device")
        let old = try makeDatabase(device.appendingPathComponent("Aardwolf.db"), value: "old")
        let other = try makeDatabase(
            device.appendingPathComponent("Other/Aardwolf-personal.db"),
            value: "other"
        )
        try old.close()
        try other.close()
        try Data("stale".utf8).write(to: device.appendingPathComponent("Aardwolf.db-wal"))
        try Data("stale".utf8).write(to: device.appendingPathComponent("Aardwolf.db-shm"))

        let staged = try MapBundle.stage(archive)
        defer { staged.discard() }
        let installed = try MapBundle.install(staged, into: device, now: Date(timeIntervalSince1970: 0))

        let backup = try #require(installed.backup)
        #expect(backup.path.hasPrefix(device.appendingPathComponent("Backups").path))
        #expect(fileManager.fileExists(atPath: backup.appendingPathComponent("Aardwolf.db-wal").path))
        #expect(try value(in: backup.appendingPathComponent("Aardwolf.db")) == "old")
        #expect(!fileManager.fileExists(atPath: device.appendingPathComponent("Aardwolf.db-wal").path))
        #expect(!fileManager.fileExists(atPath: device.appendingPathComponent("Aardwolf.db-shm").path))
        #expect(try value(in: device.appendingPathComponent("Aardwolf.db")) == "new")
        #expect(try value(in: device.appendingPathComponent("Other/Aardwolf-personal.db")) == "other")
    }

    @Test("A character goes into the device's folder for it, whatever its capitals")
    func installMatchesCapitals() throws {
        let mac = try temporaryFolder("mac")
        let shared = try makeDatabase(mac.appendingPathComponent("Aardwolf.db"), value: "shared")
        let personal = try makeDatabase(
            mac.appendingPathComponent("alpha/Aardwolf-personal.db"),
            value: "mac"
        )
        let archive = mac.appendingPathComponent("Map.protelesmap")
        try MapBundle.export(from: mac, to: archive)
        try shared.close()
        try personal.close()

        let device = try temporaryFolder("device")
        let existing = try makeDatabase(
            device.appendingPathComponent("Alpha/Aardwolf-personal.db"),
            value: "device"
        )
        try existing.close()

        let staged = try MapBundle.stage(archive)
        defer { staged.discard() }
        let installed = try MapBundle.install(staged, into: device)

        #expect(installed.characters == ["Alpha"])
        #expect(try fileManager.contentsOfDirectory(atPath: device.path).contains("Alpha"))
        #expect(try value(in: device.appendingPathComponent("Alpha/Aardwolf-personal.db")) == "mac")
    }

    @Test("No map to export is an error")
    func noMap() throws {
        let empty = try temporaryFolder("empty")
        #expect(throws: MapBundle.BundleError.noMap) {
            try MapBundle.export(from: empty, to: empty.appendingPathComponent("x.protelesmap"))
        }
    }

    @Test("A file that isn't a map archive is refused")
    func notAMapFile() throws {
        let folder = try temporaryFolder("bad")
        let file = folder.appendingPathComponent("x.protelesmap")
        try Data("not an archive".utf8).write(to: file)
        #expect(throws: MapBundle.BundleError.notAMapFile) { try MapBundle.stage(file) }
    }

    @Test("A manifest from a newer version, a hostile character name, or a non-database file is refused")
    func refusals() throws {
        func archive(manifest: String, sharedContents: Data) throws -> URL {
            let folder = try temporaryFolder("crafted")
            let content = folder.appendingPathComponent("content")
            try fileManager.createDirectory(at: content, withIntermediateDirectories: true)
            try Data(manifest.utf8).write(to: content.appendingPathComponent("manifest.json"))
            try sharedContents.write(to: content.appendingPathComponent("Aardwolf.db"))
            let url = folder.appendingPathComponent("x.protelesmap")
            try MapBundle.writeArchive(of: content, to: url)
            return url
        }
        let sqlite = Data("SQLite format 3\u{0}".utf8) + Data(count: 100)
        let newer = manifest(version: 99, characters: #"[]"#)
        #expect(throws: MapBundle.BundleError.newerVersion(99)) {
            try MapBundle.stage(archive(manifest: newer, sharedContents: sqlite))
        }
        let hostile = manifest(version: 1, characters: #"[".."]"#)
        #expect(throws: MapBundle.BundleError.badCharacterName("..")) {
            try MapBundle.stage(archive(manifest: hostile, sharedContents: sqlite))
        }
        let plain = manifest(version: 1, characters: #"[]"#)
        #expect(throws: MapBundle.BundleError.notADatabase("Aardwolf.db")) {
            try MapBundle.stage(archive(manifest: plain, sharedContents: Data("hello".utf8)))
        }
        let missing = manifest(version: 1, characters: #"["Alpha"]"#)
        #expect(throws: MapBundle.BundleError.missing("Alpha/Aardwolf-personal.db")) {
            try MapBundle.stage(archive(manifest: missing, sharedContents: sqlite))
        }
    }
}

/// Closing the mapper's store releases its files (I7, D-140): the import
/// replaces them only after this.
@Suite("MapperStore.close")
struct MapperStoreCloseTests {
    @Test(
        "After close, the database and its sidecars can be removed and the store fails like a closed database"
    )
    func close() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("close-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Aardwolf.db")
        let store = try MapperStore(url: url)
        _ = try store.loadGraph()
        store.close()
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(throws: (any Error).self) { try store.loadGraph() }
    }
}
