import Foundation
@testable import MudCore
import Testing

/// Reading a custom exit's name from the game's answer to `exits` (D-147).
/// The tables are from recorded sessions.
@Suite("ExitsInquiry")
struct ExitsInquiryTests {
    private typealias Reading = (exits: [NamedCustomExit], dispositions: [ExitsInquiry.Disposition])

    private func read(_ lines: [String]) -> Reading {
        var inquiry = ExitsInquiry()
        let dispositions = lines.map { inquiry.consume($0) }
        return (inquiry.exits, dispositions)
    }

    @Test("The bucket room: its custom exit is named, and the whole table hidden")
    func bucket() {
        let (exits, dispositions) = read([
            "Obvious exits from [ Tinkers' Guild: Second Floor ]:",
            " Up             : Tinkers' Guild: The Grand Exposition!!!",
            "(Down)          : The door is closed.",
            " Custom         : North of the Grand Plaza",
            "                  Name:  Bucket                                                ",
            "[612/612hp 616/693mn 859/859mv 26qt 280tnl] Dbl: 14>*[NOEXP]* ",
            "{ exits }"
        ])
        #expect(exits == [NamedCustomExit(command: "bucket", destination: "North of the Grand Plaza")])
        #expect(dispositions == [.hide, .hide, .hide, .hide, .hide, .pass, .finished])
    }

    @Test("Two custom exits to rooms of the same name keep their own commands")
    func two() {
        let (exits, _) = read([
            "Obvious exits from [ An Amethyst Sea ]:",
            " Custom         : An Amethyst Sea",
            "                  Name:  Slither forward                                       ",
            " Custom         : An Amethyst Sea",
            "                  Name:  Slither left                                          "
        ])
        #expect(exits.map(\.command) == ["slither forward", "slither left"])
    }

    @Test("Other output isn't touched, before the table or after it")
    func others() {
        let (exits, dispositions) = read([
            "Name: something else",
            " North          : not in a table",
            "Obvious exits from [ Entering the fog ]:",
            " North          : The forest gate",
            "Vorkane says 'Custom : me'",
            " South          : In the thick fog"
        ])
        #expect(exits.isEmpty)
        #expect(dispositions == [.pass, .pass, .hide, .hide, .pass, .pass])
    }

    @Test("No table at all still ends at the echo")
    func dark() {
        let (exits, dispositions) = read(["You can't see a thing!", "{ exits }"])
        #expect(exits.isEmpty)
        #expect(dispositions == [.pass, .finished])
    }
}
