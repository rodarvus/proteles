import Foundation
import MudCore
@testable import MudUI
import Testing

@Suite("WorldsModel", .serialized)
@MainActor
struct WorldsModelTests {
    @Test("load mirrors the seeded store and selects the active profile")
    func loadMirrorsStore() async {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let model = WorldsModel(store: ProfileStore(url: url))
        await model.load()

        #expect(model.profiles.count == 1)
        #expect(model.profiles.first?.name == "Aardwolf")
        #expect(model.activeProfile?.host == "aardmud.org")
        #expect(model.selectedID == model.activeProfileID)
    }

    @Test("A world that logs in automatically with no password here is marked, until one is saved")
    func marksMissingPassword() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = ProfileStore(url: url)
        try await store.load()
        var imported = WorldProfile(name: "Imported", host: "aardmud.org", port: 4000)
        imported.autologin = Autologin(username: "darkstar")
        try await store.add(imported)

        let model = WorldsModel(store: store, credentials: InMemoryCredentialStore())
        await model.load()
        #expect(model.withoutPassword == [imported.id])

        model.setPassword("test-only", for: imported.id)
        #expect(model.withoutPassword.isEmpty)
    }

    @Test("An iPhone opens on the list, not inside the active world's editor (#127)")
    func opensOnList() async {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let model = WorldsModel(store: ProfileStore(url: url), credentials: InMemoryCredentialStore())
        model.opensOnList = true
        await model.load()
        #expect(model.selectedID == nil)
        await model.addProfile() // a new world does open
        #expect(model.selectedID != nil)
        await model.removeSelected()
        #expect(model.selectedID == nil)
    }

    @Test("Saving a login sets the name, keeps the password out of the file, and survives a reload")
    func savesLogin() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let credentials = InMemoryCredentialStore()
        let model = WorldsModel(store: ProfileStore(url: url), credentials: credentials)
        await model.load()
        let id = try #require(model.activeProfileID)
        await model.saveLogin(character: " Rowan ", password: "hunter22", for: id)
        #expect(try !String(contentsOf: url, encoding: .utf8).contains("hunter22"))

        let again = WorldsModel(store: ProfileStore(url: url), credentials: credentials)
        await again.load()
        let plan = try again.autologinPlan(for: #require(again.activeProfile))
        #expect(plan == AutologinPlan(username: "Rowan", password: "hunter22"))
        #expect(again.withoutPassword.isEmpty)
    }

    @Test("addProfile appends and selects the new profile")
    func addProfileSelectsNew() async {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let model = WorldsModel(store: ProfileStore(url: url))
        await model.load()
        await model.addProfile()

        #expect(model.profiles.count == 2)
        let newID = try? #require(model.selectedID)
        #expect(model.profiles.contains { $0.id == newID })
        #expect(model.profiles.contains { $0.name == "New World" })
    }

    @Test("binding(for:) writes through to the store")
    func bindingWritesThrough() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let model = WorldsModel(store: ProfileStore(url: url))
        await model.load()
        let id = try #require(model.selectedID)
        let binding = try #require(model.binding(for: id))

        var edited = binding.wrappedValue
        edited.name = "Renamed"
        edited.port = 4010
        binding.wrappedValue = edited

        // In-memory reflects immediately.
        #expect(model.profiles.first { $0.id == id }?.name == "Renamed")

        // Persisted: reload a fresh model from the same file.
        // Give the write-through Task a moment to land.
        try await Task.sleep(for: .milliseconds(50))
        let reloaded = WorldsModel(store: ProfileStore(url: url))
        await reloaded.load()
        #expect(reloaded.profiles.first { $0.id == id }?.name == "Renamed")
        #expect(reloaded.profiles.first { $0.id == id }?.port == 4010)
    }

    @Test("setActive updates the active pointer")
    func setActiveUpdates() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let model = WorldsModel(store: ProfileStore(url: url))
        await model.load()
        await model.addProfile()
        let newID = try #require(model.selectedID)

        await model.setActive(newID)
        #expect(model.activeProfileID == newID)
        #expect(model.activeProfile?.id == newID)
    }

    @Test("removeSelected drops the profile and re-selects")
    func removeSelectedReselects() async throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let model = WorldsModel(store: ProfileStore(url: url))
        await model.load()
        await model.addProfile()
        let newID = try #require(model.selectedID)

        await model.removeSelected()
        #expect(!model.profiles.contains { $0.id == newID })
        #expect(model.profiles.count == 1)
        // Selection landed on a still-present profile.
        #expect(model.profiles.contains { $0.id == model.selectedID })
    }

    @Test("binding(for:) returns nil for unknown id")
    func bindingNilForUnknown() async {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url) }

        let model = WorldsModel(store: ProfileStore(url: url))
        await model.load()
        #expect(model.binding(for: UUID()) == nil)
    }
}

private func temporaryStoreURL() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
        "proteles-worldsmodel-test-\(UUID().uuidString).json"
    )
}
