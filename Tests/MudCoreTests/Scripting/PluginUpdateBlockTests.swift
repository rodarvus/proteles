import Foundation
@testable import MudCore
import Testing

/// iOS: a script can't replace plugin code, and says so (D-150). The switch is
/// forced on here, so the rule is tested on both platforms.
@Suite("LuaRuntime — plugins can't update themselves")
struct PluginUpdateBlockTests {
    private func runtime(home: URL, blocked: Bool = true) async throws -> LuaRuntime {
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Plugins/Some/data"), withIntermediateDirectories: true
        )
        let lua = try LuaRuntime()
        try await lua.loadCompatShim()
        await lua.setSQLiteDirectory(home.path)
        lua.blocksPluginUpdates = blocked
        return lua
    }

    private func temporaryHome() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    @Test("Writing a plugin's code fails with a reason, and leaves the file alone", arguments: [
        "Plugins/Some/some.xml", "Plugins/Some/lua/core.lua", "plugins/Some/SOME.XML"
    ])
    func refusesCode(path: String) async throws {
        let home = temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let lua = try await runtime(home: home)
        let effects = try await lua.run("""
        local f, err = io.open("\(home.path)/\(path)", "w")
        proteles.echo(tostring(f))
        proteles.echo(tostring(err:find("can't update themselves") ~= nil))
        proteles.echo(tostring(proteles.writeFile("\(home.path)/\(path)", "x")))
        """)
        #expect(effects.contains(.echo("nil")))
        #expect(effects.contains(.echo("true")))
        #expect(effects.contains(.echo("false")))
        #expect(effects.contains { "\($0)".contains("Import the new version from Files") })
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(path).path))
    }

    @Test("A bundled plugin, with no file of its own, gets the same answer")
    func refusesBundled() async throws {
        let home = temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let lua = try await runtime(home: home)
        let effects = try await lua.run("""
        proteles.echo(tostring(io.open(nil, "w")))
        """)
        #expect(effects.contains(.echo("nil")))
    }

    @Test("Plugins still write their data, and code files elsewhere", arguments: [
        "Plugins/Some/data/state.json", "Plugins/Some/data/list.txt", "Databases/export.xml"
    ])
    func allowsData(path: String) async throws {
        let home = temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let lua = try await runtime(home: home)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Databases"), withIntermediateDirectories: true
        )
        _ = try await lua.run("""
        local f = io.open("\(home.path)/\(path)", "w"); f:write("kept"); f:close()
        """)
        #expect(try String(contentsOf: home.appendingPathComponent(path), encoding: .utf8) == "kept")
    }

    @Test("Where it isn't blocked, a plugin can replace its file")
    func macAllows() async throws {
        let home = temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let lua = try await runtime(home: home, blocked: false)
        _ = try await lua.run("""
        local f = io.open("\(home.path)/Plugins/Some/some.xml", "w"); f:write("new"); f:close()
        """)
        let file = home.appendingPathComponent("Plugins/Some/some.xml")
        #expect(try String(contentsOf: file, encoding: .utf8) == "new")
    }
}
