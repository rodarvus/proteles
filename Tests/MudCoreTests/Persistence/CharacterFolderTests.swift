import Foundation
@testable import MudCore
import Testing

/// One character, one folder, whatever capitals it was typed with: Aardwolf
/// keeps each player's own capitals (`Gamma`), and iOS's disk tells
/// `darkstar` from `DarkStar` where the Mac's does not.
@Suite("Character folders")
struct CharacterFolderTests {
    @Test("Folders that differ only in capitals match, an exact match first")
    func matchesCapitals() {
        let entries = ["DarkStar", "darkstar", "Other", "Aardwolf.db"]
        let lower = ProtelesPaths.characterFolderNames(matching: "darkstar", among: entries)
        let upper = ProtelesPaths.characterFolderNames(matching: "DARKSTAR", among: entries)
        #expect(lower == ["darkstar", "DarkStar"])
        #expect(upper == ["DarkStar", "darkstar"])
        #expect(ProtelesPaths.characterFolderNames(matching: "Gamma", among: entries).isEmpty)
    }

    @Test("An existing folder keeps its spelling; a new character gets the name as typed")
    func reusesExistingFolder() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("characters-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: parent.appendingPathComponent("NightOwl"),
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: parent) }

        #expect(ProtelesPaths.characterFolder(named: "nightowl", in: parent).lastPathComponent == "NightOwl")
        #expect(ProtelesPaths.characterFolder(named: "MoonBeam", in: parent).lastPathComponent == "MoonBeam")
    }
}
