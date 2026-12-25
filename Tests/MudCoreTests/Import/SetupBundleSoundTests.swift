import Foundation
@testable import MudCore
import Testing

/// Sound in the setup file (I9, D-149).
@Suite("SetupBundle — sound")
struct SetupBundleSoundTests {
    private let fileManager = FileManager.default

    private func folder(_ files: [String: String]) throws -> URL {
        let home = fileManager.temporaryDirectory.appendingPathComponent("setup-sound-\(UUID().uuidString)")
        let world = ProfileDocument(profiles: [WorldProfile(name: "W", host: "h", port: 1)])
        var all = files
        all["Settings/worlds.json"] = try String(decoding: JSONEncoder().encode(world), as: UTF8.self)
        for (path, text) in all {
            let url = home.appendingPathComponent(path)
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(text.utf8).write(to: url)
        }
        return home
    }

    private func read(_ path: String, in home: URL) -> String? {
        try? String(contentsOf: home.appendingPathComponent(path), encoding: .utf8)
    }

    private func transfer(from mac: URL, to device: URL) throws -> SetupBundle.Installed {
        let archive = mac.appendingPathComponent("s.proteles")
        let manifest = try SetupBundle.export(from: mac, to: archive)
        let staged = try SetupBundle.stage(archive)
        defer { staged.discard() }
        #expect(manifest.fileCount == staged.paths.count)
        return try SetupBundle.install(staged, into: device)
    }

    @Test("Settings, sound files, rules and switches arrive; the focus switch stays on the Mac")
    func arrives() throws {
        let mac = try folder([
            "Settings/soundpack.json": "mac sounds", "Settings/notification-rules.json": "[]",
            "Settings/preferences.json": """
            {"notificationsEnabled": true, "notifyOnTells": false, "notifyWhenFocused": false, "themeID": "x"}
            """,
            "Sounds/tell.wav": "mac tell"
        ])
        let device = try folder([
            "Settings/soundpack.json": "device sounds", "Sounds/tell.wav": "device tell",
            "Sounds/own.wav": "device only"
        ])
        let installed = try transfer(from: mac, to: device)
        #expect(installed.carriedSound)
        #expect(read("Settings/soundpack.json", in: device) == "mac sounds")
        #expect(read("Sounds/tell.wav", in: device) == "mac tell")
        // A wholesale replace, like the rest of the setup: kept in the backup.
        #expect(read("Sounds/own.wav", in: device) == nil)
        #expect(installed.backup.flatMap { read("Sounds/own.wav", in: $0) } == "device only")
        #expect(SetupBundle.NotificationSwitches.load(from: device)
            == .init(notificationsEnabled: true, notifyOnTells: false))
        let switches = read("Settings/notification-switches.json", in: device) ?? ""
        #expect(!switches.contains("Focused") && !switches.contains("themeID"))
    }

    @Test("A setup without sound leaves the device's alone")
    func olderSetup() throws {
        let device = try folder([
            "Settings/soundpack.json": "device sounds", "Settings/notification-rules.json": "[]",
            "Sounds/own.wav": "device only"
        ])
        let installed = try transfer(from: folder(["Plugins/p/p.xml": "<p/>"]), to: device)
        #expect(!installed.carriedSound)
        #expect(read("Settings/soundpack.json", in: device) == "device sounds")
        #expect(read("Settings/notification-rules.json", in: device) == "[]")
        #expect(read("Sounds/own.wav", in: device) == "device only")
    }

    @Test("Exporting again after an import counts the switches once")
    func switchesOnce() throws {
        let mac = try folder([
            "Settings/preferences.json": #"{"notificationsEnabled": true}"#,
            "Settings/notification-switches.json": #"{"notificationsEnabled": false}"#
        ])
        let device = try folder([:])
        _ = try transfer(from: mac, to: device)
        #expect(SetupBundle.NotificationSwitches.load(from: device) == .init(notificationsEnabled: true))
    }
}
