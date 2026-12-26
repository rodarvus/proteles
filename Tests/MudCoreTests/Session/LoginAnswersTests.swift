import Foundation
@testable import MudCore
import Testing

/// Answers as buttons (#127), read from the pages Aardwolf sent during the
/// recorded character creation of 2026-12-25 (`character-creation-pages.json`,
/// with another name).
@Suite("Login answers")
struct LoginAnswersTests {
    struct Page: Decodable, CustomTestStringConvertible {
        let name: String
        let page: [String]
        let question: String
        var testDescription: String {
            name
        }
    }

    static func pages() throws -> [String: Page] {
        let url = try #require(Bundle.module.url(
            forResource: "Fixtures/character-creation-pages", withExtension: "json"
        ))
        let all = try JSONDecoder().decode([Page].self, from: Data(contentsOf: url))
        return Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
    }

    private func read(_ name: String) throws -> LoginAnswers? {
        let page = try #require(Self.pages()[name])
        return LoginAnswers.read(question: page.question, page: page.page)
    }

    @Test("Every recorded page offers what it lists, and nothing else", arguments: [
        ("welcome", ["New character"]),
        ("name", []), ("password", []), ("confirm", []),
        ("vi", ["Y", "N", "back"]),
        ("colour", ["Y", "N", "back"]),
        ("class", ["Mage", "Warrior", "Thief", "Ranger", "Psi", "Paladin", "Cleric", "Back"]),
        ("subclass", ["Guardian", "Knight", "Avenger", "Back"]),
        ("race", [
            "Centaur", "Vampire", "Triton", "Sprite", "Wolfen", "Troll", "Dark elf", "Diva", "Dwarf",
            "Elf", "Eldar", "Gargoyle", "Giant", "Halfling", "Human", "Naga", "Ogre", "Tigran",
            "Wraith", "Back"
        ]),
        ("gender", ["Male", "Female", "Androgyne", "Back"]),
        ("email", ["Skip"]),
        ("experience", ["1", "2", "3", "Back"]),
        ("continue", ["Continue"])
    ])
    func recorded(name: String, titles: [String]) throws {
        #expect(try read(name)?.answers.map(\.title) ?? [] == titles)
    }

    @Test("A button sends what typing it would")
    func commands() throws {
        #expect(try read("welcome")?.answers.first?.command == "new")
        #expect(try read("class")?.answers.map(\.command).prefix(2) == ["mage", "warrior"])
        #expect(try read("race")?.answers.first { $0.title == "Dark elf" }?.command == "dark elf")
        #expect(try read("email")?.answers.first?.command.isEmpty == true)
        #expect(try read("continue")?.answers.first?.command.isEmpty == true)
        #expect(try read("experience")?.answers.first?.spoken == "1, Little or no experience with MUDs.")
    }

    @Test("Only questions answered by typing keep the keyboard")
    func keyboard() throws {
        let keeping = try Self.pages().keys.sorted().filter { try read($0)?.needsKeyboard == true }
        #expect(keeping == ["email", "welcome"])
    }

    @Test("Return to continue, as an established character sees it")
    func messageOfTheDay() {
        for line in ["[ Press Return to continue ]", "[ End of Clan MOTD - Press Return to continue ]"] {
            let answers = LoginAnswers.read(question: "", page: ["Welcome to Aardwolf", line, ""])
            #expect(answers?.answers.map(\.title) == ["Continue"])
        }
        // Text after it: the game moved on.
        #expect(LoginAnswers.read(question: "", page: ["[ Press Return to continue ]", "Hello."]) == nil)
    }

    @Test("Ordinary text offers nothing")
    func nothing() {
        #expect(LoginAnswers.read(question: "Password: ", page: ["Existing profile loaded."]) == nil)
        #expect(LoginAnswers.read(question: "[160/160hp 150/150mn] > ", page: []) == nil)
        #expect(LoginAnswers
            .read(question: "Choose your fate: ", page: ["Note: read this", "carefully."]) == nil)
        #expect(LoginAnswers.read(question: "", page: ["", " "]) == nil)
    }
}
