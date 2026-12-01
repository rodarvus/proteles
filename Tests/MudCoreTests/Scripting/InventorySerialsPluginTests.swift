import Foundation
@testable import MudCore
import Testing

@Suite("InventorySerialsPlugin — intercept + capture + re-render")
struct InventorySerialsPluginTests {
    private func line(_ text: String) -> Line {
        Line(id: LineID(0), text: text)
    }

    @Test("`inventory` (and abbreviations) is consumed + requests invdata")
    func intercepts() {
        var plugin = InventorySerialsPlugin()
        #expect(plugin.handleCommand("inventory") == [.sendNoEcho("invdata")])
        #expect(plugin.handleCommand("i") == [.sendNoEcho("invdata")])
        #expect(plugin.handleCommand("inv") == [.sendNoEcho("invdata")])
        // Unrelated commands pass through.
        #expect(plugin.handleCommand("look") == nil)
        #expect(plugin.handleCommand("inventory bag") == nil) // args → plain command
    }

    @Test("The {invdata} block is gagged and re-rendered on the closing tag")
    func capturesAndRenders() {
        var plugin = InventorySerialsPlugin()
        _ = plugin.handleCommand("inventory")

        #expect(plugin.onLine(line("{invdata}")).gag) // open marker swallowed
        #expect(plugin.onLine(line("1,M,a potion,10,0,0,0,0")).gag) // rows gagged
        #expect(plugin.onLine(line("2,M,a potion,10,0,0,0,0")).gag)
        let close = plugin.onLine(line("{/invdata}"))
        #expect(close.gag) // closing marker swallowed
        // The re-render is emitted as echo effects: a header + one grouped line.
        let echoes = close.effects.compactMap { effect -> String? in
            if case .echoAard(let text) = effect { text } else { nil }
        }
        #expect(echoes.first == "@wYou are carrying:")
        #expect(echoes.contains { $0.contains("a potion") && $0.contains("[1,2]") })
    }

    /// S0b item 4 Q4: the state model takes the block first and hands its
    /// carried list over; the plugin renders that, not its own buffer.
    @Test("At the closing marker the carried list is the state model's")
    func rendersFromModel() {
        var plugin = InventorySerialsPlugin()
        _ = plugin.handleCommand("inventory")
        var tracker = ActionableStateTracker()
        var echoes: [String] = []
        let block = ["{invdata}", "1,M,a potion,10,8,0,-1,-1", "2,M,a potion,10,8,0,-1,-1", "{/invdata}"]
        for text in block {
            let line = Line(id: LineID(0), timestamp: Date(timeIntervalSince1970: 7), text: text)
            var state = tracker.ingest(line)
            if text == "{/invdata}" {
                // A model that lists something else shows whose list is drawn.
                state = .init(state: true, entities: [.items])
                tracker.state.items.replaceCarried(
                    with: [ItemRow.parse("3,,a torch,5,1,0,-1,-1")].compactMap(\.self),
                    at: line.timestamp
                )
            }
            if !state.entities.isEmpty { _ = plugin.onStateChange(tracker.state, changed: state.entities) }
            echoes += plugin.onLine(line).effects.compactMap { effect -> String? in
                if case .echoAard(let text) = effect { text } else { nil }
            }
        }
        #expect(echoes.count == 2)
        #expect(echoes.last?.contains("a torch@w  [3]") == true)
    }

    @Test("Through the engine, `i` renders the model's list, grouped")
    func throughEngine() async throws {
        let engine = try ScriptEngine()
        await engine.registerNativePlugin(InventorySerialsPlugin())
        let sent = await engine.expandInputForDispatch("i")
        #expect(sent == .effects([.sendNoEcho("invdata")]))
        var echoes: [String] = []
        for text in ["{invdata}", "1,M,a potion,10,8,0,-1,-1", "2,M,a potion,10,8,0,-1,-1", "{/invdata}"] {
            let result = await engine.process(Line(id: LineID(0), text: text))
            #expect(result.gag)
            echoes += result.effects.compactMap { effect -> String? in
                if case .echoAard(let text) = effect { text } else { nil }
            }
        }
        #expect(echoes == ["@wYou are carrying:", "@W( 2) @w@B(M)@w a potion@w  [1,2]  @W(@G10@W)@w"])
        #expect(await engine.actionableState.items.carried?.objectIDs == [1, 2])
    }

    @Test("Lines are untouched when no inventory command is in flight")
    func passthroughWhenIdle() {
        var plugin = InventorySerialsPlugin()
        let result = plugin.onLine(line("A goblin attacks you!"))
        #expect(!result.gag)
        #expect(result.effects.isEmpty)
    }

    @Test("keyring list / vault list request their data form and capture their tags")
    func keyringAndVault() {
        var plugin = InventorySerialsPlugin()
        #expect(plugin.handleCommand("keyring list") == [.sendNoEcho("keyring data")])
        #expect(plugin.onLine(line("{keyring}")).gag)
        #expect(plugin.onLine(line("9,K,a brass key,1,0,0,0,0")).gag)
        let close = plugin.onLine(line("{/keyring}"))
        let echoes = close.effects.compactMap { effect -> String? in
            if case .echoAard(let text) = effect { text } else { nil }
        }
        #expect(echoes.first == "@C** Items on Keyring **@w")
        #expect(echoes.contains { $0.contains("a brass key") })

        // vault uses its own command + tags.
        #expect(plugin.handleCommand("vault list") == [.sendNoEcho("vault data")])
        #expect(plugin.onLine(line("{vault}")).gag)
        #expect(plugin.onLine(line("{/vault}")).effects.contains { effect in
            if case .echoAard(let text) = effect { return text == "@C** Vault **@w" }
            return false
        })
    }

    @Test("color command sets + persists the serial colour, and re-render uses it")
    func colourCommand() {
        var plugin = InventorySerialsPlugin()
        let effects = plugin.handleCommand("inventory serials color @R")
        #expect(effects?.contains { effect in
            if case .persistPluginState = effect { true } else { false }
        } == true)

        // It survives a persist/restore round-trip…
        let data = try? #require(plugin.persistentState)
        var restored = InventorySerialsPlugin()
        if let data { restored.restore(from: data) }
        // …and the chosen colour reaches the rendered serial brackets.
        _ = restored.handleCommand("inventory")
        _ = restored.onLine(line("{invdata}"))
        _ = restored.onLine(line("1,M,a wand,10,0,0,0,0"))
        let close = restored.onLine(line("{/invdata}"))
        let rendered = close.effects.compactMap { effect -> String? in
            if case .echoAard(let text) = effect { text } else { nil }
        }
        #expect(rendered.contains { $0.contains("@R") })
    }
}
