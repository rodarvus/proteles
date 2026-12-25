import Foundation

/// Commands that carry the player's password as an argument, so recordings,
/// the on-screen echo and the saved scrollback never keep it in plain text.
///
/// Only commands Aardwolf's own help shows taking a password are listed:
///
/// - `classchange <password> <subclass> <race> [options]`
/// - `password <old password> <new password>`
/// - `delete <password>`
///
/// A password may be written in quotes. Add others only with the game's
/// syntax as evidence.
public enum SensitiveCommands {
    static let redaction = "<redacted>"

    private struct Command {
        let name: String
        /// How short the command may be typed: masking a harmless argument is
        /// fine, missing a password is not.
        let minimumPrefix: Int
        /// How many arguments, from the first, are passwords.
        let passwords: Int
    }

    private static let commands = [
        Command(name: "classchange", minimumPrefix: 6, passwords: 1),
        Command(name: "password", minimumPrefix: 4, passwords: 2),
        Command(name: "delete", minimumPrefix: 3, passwords: 1)
    ]

    /// `command` with its password arguments replaced by `<redacted>`, or nil
    /// when it carries none.
    public static func masked(_ command: String) -> String? {
        let leading = command.prefix { $0.isWhitespace }
        var rest = command.dropFirst(leading.count)
        let verb = rest.prefix { !$0.isWhitespace }
        let typed = verb.lowercased()
        guard let match = commands.first(where: {
            typed.count >= $0.minimumPrefix && $0.name.hasPrefix(typed)
        }) else { return nil }

        rest = rest.dropFirst(verb.count)
        var result = String(leading) + String(verb)
        var found = false
        for _ in 0..<match.passwords {
            let gap = rest.prefix { $0.isWhitespace }
            let argument = rest.dropFirst(gap.count)
            guard !argument.isEmpty else { break }
            found = true
            result += String(gap) + redaction
            rest = argument.dropFirst(secretLength(in: argument))
        }
        return found ? result + String(rest) : nil
    }

    /// How long the password that starts `argument` is: one word, or in
    /// quotes up to the matching quote (or the end).
    private static func secretLength(in argument: Substring) -> Int {
        guard let quote = argument.first, quote == "'" || quote == "\"" else {
            return argument.prefix { !$0.isWhitespace }.count
        }
        let body = argument.dropFirst()
        guard let closing = body.firstIndex(of: quote) else { return argument.count }
        return body.distance(from: body.startIndex, to: closing) + 2
    }
}
