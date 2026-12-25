import Foundation

/// Native port of the Aardwolf package's `aard_prompt_fixer` (Fiendish): make
/// sure the game's prompts end their line.
///
/// A prompt that doesn't end in `%c`, Aardwolf's code for a line break, stays
/// open, and whatever the game sends next lands on the end of it. Anything
/// that looks for the start of a line then misses it: dinv's markers and
/// `{eqdata}` (#128), Search and Destroy, the player's own triggers. A new
/// character's default prompt has no `%c`.
///
/// So once the character is in the game this asks for the prompts (GMCP
/// `request prompt`, answered by `char.prompts`), and adds the `%c` where it's
/// missing. The game stores it with the character, so it happens once. This
/// takes back part of D-35, which dropped the plugin for the telnet go-ahead
/// signal: Aardwolf doesn't send one.
///
/// Unlike the reference, a prompt that already ends its line is left as it is,
/// but for a space after the `%c`, which would start every following line.
public struct PromptFixer: NativePlugin {
    public let metadata = NativePluginMetadata(
        id: "com.proteles.promptfixer",
        name: "Prompt Fixer",
        author: "Proteles (after Fiendish)",
        version: "1.0",
        summary: "Make sure your game prompts end with a line break, so triggers and plugins "
            + "see each line on its own."
    )

    public var help: NativePluginHelp {
        NativePluginHelp(
            overview: "Checks your prompt and battle prompt when you enter the game and when you "
                + "change them. If one doesn't end with %c, a line break, the next line sticks to "
                + "it, and plugins such as dinv miss it. This adds the %c and tells you. The "
                + "game remembers it with your character."
        )
    }

    /// As long as the reference lets a prompt get, colour codes not counted.
    static let longest = 80

    /// Asked for the prompts on entering the game, this connection.
    private var checkedOnEntry = false
    /// Asked, and not answered yet.
    private var awaitingPrompts = false
    /// What was sent this connection. Never sent twice: a game that doesn't
    /// keep it would otherwise be asked for ever.
    private var sent: Set<String> = []

    public init() {}

    public mutating func install() -> [ScriptEffect] {
        reset()
    }

    public mutating func connect() -> [ScriptEffect] {
        reset()
    }

    private mutating func reset() -> [ScriptEffect] {
        checkedOnEntry = false
        awaitingPrompts = false
        sent = []
        return []
    }

    public mutating func onGMCP(package: String, json: String) -> [ScriptEffect] {
        switch package.lowercased() {
        case "char.status":
            // Active or fighting, as the reference waits for.
            guard !checkedOnEntry, let state = SessionController.charStatusState(json),
                  state == 3 || state == 8 else { return [] }
            checkedOnEntry = true
            return request()
        case "char.prompts":
            awaitingPrompts = false
            guard let data = json.data(using: .utf8),
                  let prompts = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return [] }
            return fix(prompts["main"], command: "prompt", name: "prompt")
                + fix(prompts["battle"], command: "bprompt", name: "battle prompt")
        default:
            return []
        }
    }

    /// The game confirming a changed prompt: look at it again.
    public mutating func onLine(_ line: Line) -> ScriptEngine.LineDisposition {
        guard line.text.hasPrefix("Prompt set to") || line.text.hasPrefix("Battle prompt set to")
        else { return .init() }
        return .init(effects: request())
    }

    private mutating func request() -> [ScriptEffect] {
        guard !awaitingPrompts else { return [] }
        awaitingPrompts = true
        return [.sendGMCP("request prompt")]
    }

    private mutating func fix(_ value: Any?, command: String, name: String) -> [ScriptEffect] {
        guard let prompt = value as? String, let fixed = Self.endingItsLine(prompt) else { return [] }
        let line = "\(command) \(fixed)"
        guard sent.insert(line).inserted else { return [] }
        let length = AardwolfColor.stripped(fixed).count
        guard length <= Self.longest else {
            return [.note(
                text: "Your \(name) doesn't end with a line break, so plugins can miss the line "
                    + "after it. It's too long for Proteles to change. Add %c to its end yourself: "
                    + "see help prompt.",
                foreground: "orange",
                background: nil
            )]
        }
        return [
            // `;` separates commands on the way out; doubled, it is itself.
            .sendNoEcho(line.replacingOccurrences(of: ";", with: ";;")),
            .note(
                text: "Proteles added a line break (%c) to the end of your \(name), so plugins can "
                    + "tell it from the line after it.",
                foreground: "orange",
                background: nil
            )
        ]
    }

    /// `prompt` ending its line, or nil when it already does, or is empty.
    static func endingItsLine(_ prompt: String) -> String? {
        var kept = Substring(prompt)
        var hadSpace = false
        // Colour codes and spaces at the end: they print nothing of their own.
        while !kept.isEmpty {
            if kept.last?.isWhitespace == true {
                kept.removeLast()
                hadSpace = true
            } else if let code = colourCodeAtEnd(of: kept) {
                kept = kept[..<code]
            } else {
                break
            }
        }
        guard !kept.isEmpty else { return nil }
        if kept.hasSuffix("%c") { return hadSpace ? String(kept) : nil }
        return kept + "%c"
    }

    /// Where the colour code that ends `text` starts (`@w`, `@x123`), or nil.
    /// A doubled `@@` prints an `@`, so `@@w` ends in no code.
    private static func colourCodeAtEnd(of text: Substring) -> Substring.Index? {
        guard let code = text.range(of: #"@(x\d{1,3}|[a-zA-Z])$"#, options: .regularExpression)
        else { return nil }
        let signs = text[...code.lowerBound].reversed().prefix { $0 == "@" }.count
        return signs.isMultiple(of: 2) ? nil : code.lowerBound
    }
}
