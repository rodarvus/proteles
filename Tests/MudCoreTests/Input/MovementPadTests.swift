@testable import MudCore
import Testing

/// The movement pad's keys from the room's exits (D-137, I4 #98; D-147).
@Suite("MovementPad")
struct MovementPadTests {
    private func exit(_ command: String, closed: Bool? = false) -> RoomExits.Exit {
        RoomExits.Exit(
            command: command, isCustom: false, destination: .unknown, closed: closed, listedBy: .exitsLine
        )
    }

    private func custom(_ command: String, to name: String? = nil) -> RoomExits.Exit {
        RoomExits.Exit(
            command: command,
            isCustom: true,
            destination: .mapped("2"),
            closed: nil,
            listedBy: .mapper,
            destinationName: name
        )
    }

    private func room(
        _ exits: [RoomExits.Exit], other: Bool? = false, mapped: Bool = true, num: Int = 1
    ) -> RoomExits {
        RoomExits(room: num, exits: exits, otherShown: other, mapperAnswered: mapped)
    }

    private func key(_ direction: MovementPad.Direction, _ exits: RoomExits?) -> MovementPad.Key? {
        MovementPad.keys(for: exits)[direction]
    }

    // MARK: - Direction keys

    @Test("No room known: every key is shown as normal and sends its direction")
    func unknownRoom() {
        let keys = MovementPad.keys(for: nil)
        #expect(MovementPad.Direction.allCases.allSatisfy {
            keys[$0] == .init(state: .unknown, command: $0.rawValue, openCommand: "open \($0.rawValue)")
        })
    }

    @Test("Exits are open and missing ones absent, both sending the plain direction")
    func plainExits() {
        let exits = room([exit("north"), exit("down", closed: nil)])
        #expect(key(.north, exits) == .init(state: .open, command: "north", openCommand: "open north"))
        // Listed by room.info only: no door information.
        #expect(key(.down, exits)?.state == .open)
        #expect(key(.south, exits) == .init(state: .absent, command: "south", openCommand: "open south"))
    }

    @Test("A closed door the map has a command for sends that command")
    func mappedDoor() {
        let exits = room([exit("west", closed: true), custom("open gate;w")])
        #expect(key(.west, exits) == .init(state: .door, command: "open gate;w", openCommand: "open gate"))
    }

    @Test("A closed door the map doesn't know is opened by direction, then walked")
    func unmappedDoor() {
        #expect(key(.west, room([exit("west", closed: true)]))
            == .init(state: .door, command: "open west;west", openCommand: "open west"))
    }

    @Test("A door the game shows open gets the plain direction")
    func openDoor() {
        let exits = room([exit("west", closed: false), custom("open gate;west")])
        #expect(key(.west, exits) == .init(state: .open, command: "west", openCommand: "open gate"))
    }

    @Test("A door the game doesn't list is lit when the map has its command")
    func hiddenDoor() {
        let exits = room([exit("north"), custom("open trapdoor;up")])
        #expect(key(.up, exits)
            == .init(state: .door, command: "open trapdoor;up", openCommand: "open trapdoor"))
    }

    @Test("With no exits line yet, the map's command is used")
    func noExitsLine() {
        let exits = room([exit("east", closed: nil), custom("open east;east")], other: nil)
        #expect(key(.east, exits)?.command == "open east;east")
    }

    @Test("Two openers for one direction: the first by command, as the Mapper picks")
    func twoOpeners() {
        let exits = room([exit("west", closed: true), custom("open gate;w"), custom("open gate;west")])
        #expect(key(.west, exits)?.command == "open gate;w")
    }

    @Test("Only `open <something>;<direction>` is a door opener", arguments: [
        "north", "enter portal", "open west", "open west;west;south", "north;open east;east",
        "open west;enter hole", "knock door;west", "open;west"
    ])
    func notOpeners(command: String) {
        #expect(MovementPad.DoorOpener(command) == nil)
        let keys = MovementPad.keys(for: room([custom(command)]))
        #expect(keys.values.allSatisfy { $0.state == .absent })
    }

    // MARK: - The custom-exit row

    @Test("Door openers stay out of the row; the rest keep the map's order")
    func rowExits() {
        let exits = room([exit("west"), custom("climb tree"), custom("enter hole"), custom("open west;west")])
        guard case .exits(let keys) = MovementPad.customExitRow(for: exits) else {
            Issue.record("no exits in the row")
            return
        }
        #expect(keys.map(\.command) == ["climb tree", "enter hole"])
    }

    @Test("A short command is its own label; a long one or a script is named by where it leads")
    func labels() {
        let script = "buy 2;run wn;board;run 3e"
        let exits = room([
            custom("enter painting", to: "A Gallery"),
            custom("say I wish to see the genie", to: "The Lamp"),
            custom(script, to: "The Train"),
            custom("run 3e;wait(2);board")
        ])
        guard case .exits(let keys) = MovementPad.customExitRow(for: exits) else {
            Issue.record("no exits in the row")
            return
        }
        #expect(keys.map(\.label) == ["enter painting", "The Lamp", "The Train", "run 3e…"])
        #expect(keys[2].command == script)
        #expect(keys[0].destination == "A Gallery")
    }

    @Test("An `other` exit the map doesn't have is offered for mapping")
    func unmappedExit() {
        #expect(MovementPad.customExitRow(for: room([exit("north")], other: true)) == .unmapped)
        // A mapped door doesn't account for `other`.
        let door = room([exit("west"), custom("open west;west")], other: true)
        #expect(MovementPad.customExitRow(for: door) == .unmapped)
        // Not before the Mapper answers, nor where it can't map.
        #expect(MovementPad.customExitRow(for: room([], other: true, mapped: false)) == .empty)
        #expect(MovementPad.customExitRow(for: room([], other: true, num: -1)) == .empty)
        #expect(MovementPad.customExitRow(for: room([exit("north")])) == .empty)
        #expect(MovementPad.customExitRow(for: nil) == .empty)
    }

    // MARK: - The starter page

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
