import Foundation
@testable import MudCore
import Testing

/// A button's second command (D-136 "flip", I4 #98) and the starter page.
@Suite("Button flip and the starter page")
struct ButtonFlipTests {
    @Test("A button file written before flip loads, with no flip")
    func olderFileLoads() throws {
        let button = CommandButton(label: "look", action: .command("look"))
        var json = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(button)
        ) as? [String: Any])
        json.removeValue(forKey: "flip")
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(CommandButton.self, from: data)
        #expect(decoded.flip == nil)
        #expect(decoded.label == "look")
    }

    @Test("Flip round-trips through the button file")
    func roundTrip() throws {
        let button = CommandButton(
            label: "N",
            action: .command("north"),
            flip: .init(label: "open N", action: .command("open north"))
        )
        let decoded = try JSONDecoder().decode(CommandButton.self, from: JSONEncoder().encode(button))
        #expect(decoded == button)
    }

    @Test("A script's update keeps a button's flip")
    func scriptUpdateKeepsFlip() {
        var bar = ButtonBar(groups: [ButtonGroup(
            name: "Aardwolf",
            buttons: ButtonBar.firstStarterDirections
        )])
        bar.apply(.add(group: "Aardwolf", label: "N", command: "run n"))
        let north = bar.button(label: "N")
        #expect(north?.action == .command("run n"))
        #expect(north?.flip?.action == .command("open north"))
    }
}
