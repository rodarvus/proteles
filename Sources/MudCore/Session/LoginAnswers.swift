import Foundation

/// The answers a login or character-creation question offers, read from the
/// game's own text (#127, D-153), so the iOS app can show them as buttons.
/// Nothing here knows Aardwolf's classes or races: a question we don't
/// recognise simply offers none, and typing works as ever.
public struct LoginAnswers: Sendable, Equatable {
    /// One button.
    public struct Answer: Sendable, Equatable, Identifiable {
        /// What the button says.
        public let title: String
        /// What it sends, exactly as if typed. Empty is a bare Return.
        public let command: String
        /// What VoiceOver says, when the title alone isn't enough.
        public let spoken: String?

        public init(_ title: String, sends command: String, spoken: String? = nil) {
            self.title = title
            self.command = command
            self.spoken = spoken
        }

        public var id: String {
            title
        }
    }

    public let answers: [Answer]
    /// The question is mainly answered by typing (a name, an email address),
    /// so the keyboard should stay.
    public let needsKeyboard: Bool

    public init(_ answers: [Answer], needsKeyboard: Bool = false) {
        self.answers = answers
        self.needsKeyboard = needsKeyboard
    }

    /// Read the answers to `question` (the unfinished text the game is waiting
    /// on, or empty) given `page`, the lines received since the last answer.
    /// Nil when nothing is recognised.
    public static func read(question: String, page: [String]) -> LoginAnswers? {
        let question = question.trimmingCharacters(in: .whitespaces)
        // The name question is waiting even when its line was ended for it: the
        // game's reply to our own `rawcolor on` can land right behind it.
        let last = page.last { !isBlank($0) } ?? ""
        if (question.isEmpty ? last : question).contains(Autologin.defaultUsernamePrompt) {
            return LoginAnswers([Answer("New character", sends: "new")], needsKeyboard: true)
        }
        guard !question.isEmpty else { return pressReturn(last) }
        if question.localizedCaseInsensitiveContains("(optional)") {
            return LoginAnswers(
                [Answer("Skip", sends: "", spoken: "Skip this question")],
                needsKeyboard: true
            )
        }
        var found = bracketed(question)
        if found.isEmpty { found = numbered(page) }
        if found.isEmpty, question.hasPrefix("Choose your") { found = named(page) }
        guard !found.isEmpty else { return nil }
        if let back = quotedBack(question), !found.contains(where: { $0.command.lowercased() == "back" }) {
            found.append(back)
        }
        return LoginAnswers(found)
    }

    // MARK: - The shapes

    /// `[ Press return to continue ]`, a line of its own rather than a
    /// question. Only when it's the last thing on the page.
    private static func pressReturn(_ line: String) -> LoginAnswers? {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("["), text.hasSuffix("]"), text.localizedCaseInsensitiveContains("press return")
        else { return nil }
        return LoginAnswers([Answer("Continue", sends: "")])
    }

    /// `Use Color? [Y/N/back] : `
    private static func bracketed(_ question: String) -> [Answer] {
        guard let open = question.lastIndex(of: "["),
              let close = question[open...].firstIndex(of: "]")
        else { return [] }
        let options = question[question.index(after: open)..<close]
            .split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard options.count > 1, options.allSatisfy(isName) else { return [] }
        return unique(options.map { option in
            switch option {
            case "Y": Answer(option, sends: option, spoken: "Yes")
            case "N": Answer(option, sends: option, spoken: "No")
            default: Answer(option, sends: option)
            }
        })
    }

    /// `  1.) Little or no experience with MUDs.`
    private static func numbered(_ page: [String]) -> [Answer] {
        let found = page.compactMap { line -> Answer? in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard let mark = text.range(of: ".) ") else { return nil }
            let number = String(text[..<mark.lowerBound])
            guard !number.isEmpty, number.count <= 2, number.allSatisfy(\.isNumber) else { return nil }
            return Answer(number, sends: number, spoken: "\(number), \(text[mark.upperBound...])")
        }
        return found.count > 1 ? unique(found) : []
    }

    /// `Mage     : High powered spellcasting class…`, and the comma-separated
    /// lines under `Other races available:`.
    private static func named(_ page: [String]) -> [Answer] {
        var names: [String] = []
        var inList = false
        for line in page {
            let text = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix(while: { $0 == " " }).count
            if inList {
                let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                if !parts.isEmpty, parts.allSatisfy(isName) {
                    names += parts
                    continue
                }
                inList = false
            }
            if text.hasPrefix("Other "), text.hasSuffix("available:") {
                inList = true
                continue
            }
            // A description's own continuation lines are indented further.
            guard indent <= 3, let colon = text.firstIndex(of: ":") else { continue }
            let name = text[..<colon].trimmingCharacters(in: .whitespaces)
            let rest = text[text.index(after: colon)...]
            guard rest.first == " ", !isBlank(String(rest)), isName(name), name.first?.isUppercase == true
            else { continue }
            names.append(name)
        }
        return names.count > 1 ? unique(names.map { Answer($0, sends: $0.lowercased()) }) : []
    }

    /// `… or 'Back' to go back`
    private static func quotedBack(_ question: String) -> Answer? {
        guard question.range(of: "'back'", options: .caseInsensitive) != nil else { return nil }
        return Answer("Back", sends: "back")
    }

    // MARK: - Helpers

    /// One or two words of letters: a name, not a sentence.
    private static func isName(_ text: String) -> Bool {
        let words = text.split(separator: " ")
        return (1...2).contains(words.count) && text.count <= 20
            && text.allSatisfy { $0.isLetter || $0 == " " || $0 == "'" || $0 == "-" }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    private static func unique(_ answers: [Answer]) -> [Answer] {
        var seen = Set<String>()
        return answers.filter { seen.insert($0.title.lowercased()).inserted }
    }
}
