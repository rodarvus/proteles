import Foundation
@testable import MudCore
import Testing

/// The Mac's macros become buttons on iOS after an import (D-143).
@Suite("SetupBundle macros to buttons")
struct SetupBundleMacrosTests {
    private let fileManager = FileManager.default

    private func scriptsFolder() throws -> URL {
        let url = fileManager.temporaryDirectory.appendingPathComponent("scripts-\(UUID().uuidString)")
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ value: some Encodable, _ path: String, in scripts: URL) throws {
        let url = scripts.appendingPathComponent(path)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(value).write(to: url)
    }

    private func bar(_ character: String, in scripts: URL) throws -> ButtonBar {
        let data = try Data(contentsOf: scripts.appendingPathComponent("\(character)/buttonBar.json"))
        return try JSONDecoder().decode(ButtonBar.self, from: data)
    }

    private static let f5 = KeyChord(keyCode: 96)
    private static func keyName(_ chord: KeyChord) -> String {
        "key \(chord.keyCode)"
    }

    @Test("A character's macros become a Macros page after its buttons, keeping their keys")
    func perCharacter() throws {
        let scripts = try scriptsFolder()
        let existing = ButtonBar(groups: [ButtonGroup(name: "Mine", buttons: [
            CommandButton(label: "look", action: .command("look"))
        ])])
        try write(existing, "alpha/buttonBar.json", in: scripts)
        let macros = [
            Macro(name: "Heal", chord: Self.f5, action: .send("cast heal")),
            Macro(chord: KeyChord(keyCode: 97), action: .command("flee")),
            Macro(name: "Off", chord: KeyChord(keyCode: 98), action: .send("x"), enabled: false),
            Macro(chord: KeyChord(keyCode: 0), action: .command("recall"), label: "Recall")
        ]
        try write(macros, "alpha/macros.json", in: scripts)

        let made = try SetupBundle.convertMacrosToButtons(inScripts: scripts, keyName: Self.keyName)

        #expect(made == 3)
        let groups = try bar("alpha", in: scripts).groups
        #expect(groups.map(\.name) == ["Mine", "Macros"])
        let buttons = groups[1].buttons
        #expect(buttons.map(\.label) == ["Heal", "key 97", "Recall"])
        #expect(buttons[0].action == .send("cast heal"))
        #expect(buttons[0].hotkeyEcho == Self.f5)
        #expect(buttons[2].hotkeyEcho == nil)
        #expect(!fileManager.fileExists(atPath: scripts.appendingPathComponent("alpha/macros.json").path))
    }

    @Test("Shared macros go to every character, and the shared file goes")
    func shared() throws {
        let scripts = try scriptsFolder()
        var scope = ScriptScope()
        scope.macros = true
        try write(scope, "scope.json", in: scripts)
        try write(
            [Macro(name: "Heal", chord: Self.f5, action: .send("cast heal"))],
            "_shared/macros.json",
            in: scripts
        )
        try write([String](), "alpha/triggers.json", in: scripts)
        try write([String](), "beta/triggers.json", in: scripts)

        let made = try SetupBundle.convertMacrosToButtons(inScripts: scripts, keyName: Self.keyName)

        #expect(made == 2)
        #expect(try bar("alpha", in: scripts).groups.map(\.name) == ["Macros"])
        #expect(try bar("beta", in: scripts).groups.first?.buttons.first?.label == "Heal")
        #expect(!fileManager.fileExists(atPath: scripts.appendingPathComponent("_shared/macros.json").path))
    }

    @Test("A character without macros keeps its buttons as they were")
    func noMacros() throws {
        let scripts = try scriptsFolder()
        let existing = ButtonBar(groups: [ButtonGroup(name: "Mine")])
        try write(existing, "alpha/buttonBar.json", in: scripts)
        #expect(try SetupBundle.convertMacrosToButtons(inScripts: scripts, keyName: Self.keyName) == 0)
        #expect(try bar("alpha", in: scripts) == existing)
    }
}
