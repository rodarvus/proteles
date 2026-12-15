import Foundation
@testable import MudCore
import Testing

@Suite("SessionLayout — the iOS per-world peek state (I5, D-139)")
struct SessionLayoutTests {
    @Test("A fresh layout has no peek open and every peek compact")
    func defaults() {
        let layout = SessionLayout()
        #expect(layout.openPeek == nil)
        #expect(SessionLayout.Panel.allCases.allSatisfy { !layout.isTall($0) })
    }

    @Test("Toggling opens a peek, opening another replaces it, toggling the open one closes it")
    func toggle() {
        var layout = SessionLayout()
        layout.toggle(.group)
        #expect(layout.openPeek == .group)
        layout.toggle(.character)
        #expect(layout.openPeek == .character)
        layout.toggle(.character)
        #expect(layout.openPeek == nil)
        layout.toggle(.channels)
        layout.close()
        #expect(layout.openPeek == nil)
    }

    @Test("Each peek keeps its own size")
    func sizes() {
        var layout = SessionLayout()
        layout.setTall(true, for: .channels)
        #expect(layout.isTall(.channels))
        #expect(!layout.isTall(.group))
        layout.setTall(false, for: .channels)
        #expect(!layout.isTall(.channels))
    }

    @Test("A layout survives encoding and decoding")
    func roundTrip() throws {
        var layout = SessionLayout()
        layout.toggle(.character)
        layout.setTall(true, for: .channels)
        let decoded = try JSONDecoder().decode(SessionLayout.self, from: JSONEncoder().encode(layout))
        #expect(decoded == layout)
    }

    @Test(
        "Decoding drops unknown panels, and a first-I5-build layout (with its dock) decodes to the default"
    )
    func tolerantDecode() throws {
        let json = #"{"openPeek": "room", "tall": ["channels", "lenses"]}"#
        let layout = try JSONDecoder().decode(SessionLayout.self, from: Data(json.utf8))
        #expect(layout.openPeek == nil)
        #expect(layout.isTall(.channels))
        #expect(layout.tall == [.channels])

        let old = #"{"dockShown": false, "dockWidth": 400, "order": ["room"], "lastSheet": "group"}"#
        #expect(try JSONDecoder().decode(SessionLayout.self, from: Data(old.utf8)) == SessionLayout())
    }

    @Test("Each world keeps its own layout, and a world without one gets the default")
    func perWorld() throws {
        let defaults = try #require(UserDefaults(suiteName: "SessionLayoutTests-\(UUID().uuidString)"))
        let first = UUID()
        let second = UUID()
        var layout = SessionLayout()
        layout.toggle(.group)
        layout.save(world: first, to: defaults)

        #expect(SessionLayout.load(world: first, from: defaults) == layout)
        #expect(SessionLayout.load(world: second, from: defaults) == SessionLayout())

        defaults.set(Data("not json".utf8), forKey: SessionLayout.defaultsKey(world: second))
        #expect(SessionLayout.load(world: second, from: defaults) == SessionLayout())
    }
}
