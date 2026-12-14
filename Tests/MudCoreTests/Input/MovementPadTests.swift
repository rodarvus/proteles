@testable import MudCore
import Testing

/// The movement pad's key states from the room's exits (D-137, I4 #98).
@Suite("MovementPad")
struct MovementPadTests {
    private func exit(_ command: String, closed: Bool? = false, custom: Bool = false) -> RoomExits.Exit {
        RoomExits.Exit(
            command: command,
            isCustom: custom,
            destination: .unknown,
            closed: closed,
            listedBy: custom ? .mapper : .exitsLine
        )
    }

    @Test("No room known: every key is shown as normal")
    func unknownRoom() {
        let states = MovementPad.states(for: nil)
        #expect(MovementPad.Direction.allCases.allSatisfy { states[$0] == .unknown })
    }

    @Test("Exits are open, missing ones absent, a closed door marked")
    func states() {
        let exits = RoomExits(
            room: 1,
            exits: [exit("north"), exit("east", closed: true), exit("down", closed: nil)],
            otherShown: false,
            mapperAnswered: true
        )
        let states = MovementPad.states(for: exits)
        #expect(states[.north] == .open)
        #expect(states[.east] == .closedDoor)
        #expect(states[.down] == .open) // listed by room.info only: no door information
        #expect(states[.south] == .absent)
        #expect(states[.west] == .absent)
        #expect(states[.up] == .absent)
    }

    @Test("A custom exit never lights a compass key")
    func customExit() {
        let exits = RoomExits(
            room: 1,
            exits: [exit("north", custom: true)],
            otherShown: true,
            mapperAnswered: true
        )
        #expect(MovementPad.states(for: exits)[.north] == .absent)
    }

    @Test("Commands: a tap moves, a drag off opens the door")
    func commands() {
        #expect(MovementPad.Direction.west.command == "west")
        #expect(MovementPad.Direction.up.openCommand == "open up")
        #expect(MovementPad.Direction.down.letter == "D")
    }

    @Test("The starter page has no directions now")
    func starterPage() {
        let labels = ButtonBar.aardwolfStarter().groups.flatMap(\.buttons).map(\.label)
        #expect(labels == ["look", "scan", "score", "inventory", "equipment", "affects"])
    }

    @Test("The first starter page's directions are removed, an edited one stays")
    func cleanup() throws {
        var edited = ButtonBar.firstStarterDirections[0]
        edited.action = .command("run n")
        let page = ButtonGroup(
            name: "Aardwolf",
            buttons: [edited] + ButtonBar.firstStarterDirections.dropFirst()
                + [CommandButton(label: "look", action: .command("look"))]
        )
        let cleaned = try #require(ButtonBar(groups: [page]).removingFirstStarterDirections())
        #expect(cleaned.groups[0].buttons.map(\.label) == ["N", "look"])
        #expect(cleaned.removingFirstStarterDirections() == nil)
    }
}
