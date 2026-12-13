import Foundation

/// Commands that carry the player's password as an argument, so recordings,
/// the on-screen echo and the saved scrollback never keep it in plain text.
///
/// Only commands Aardwolf's own help shows taking a password are listed:
/// `classchange <password> <subclass> <race> [options]`, also written with the
/// password in quotes. Add others only with the game's syntax as evidence.
public enum SensitiveCommands {
    static let redaction = "<redacted>"

    /// The `classchange` command as typed: the full word or a prefix of at
    /// least this many letters (masking a harmless argument is fine; missing
    /// a password is not).
    private static let classchange = "classchange"
    private static let minimumPrefix = 6

    /// `command` with its password argument replaced by `<redacted>`, or nil
    /// when it carries none.
    public static func masked(_ command: String) -> String? {
        let leading = command.prefix { $0.isWhitespace }
        let rest = command.dropFirst(leading.count)
        let verb = rest.prefix { !$0.isWhitespace }
        let lowered = verb.lowercased()
        guard lowered.count >= minimumPrefix, classchange.hasPrefix(lowered) else { return nil }

        let afterVerb = rest.dropFirst(verb.count)
        let gap = afterVerb.prefix { $0.isWhitespace }
        let argument = afterVerb.dropFirst(gap.count)
        guard let first = argument.first else { return nil }
        let secretLength: Int
        if first == "'" || first == "\"" {
            // A quoted password runs to the matching quote (or the end).
            let body = argument.dropFirst()
            let closing = body.firstIndex(of: first)
            secretLength = closing.map { body.distance(from: body.startIndex, to: $0) + 2 } ?? argument.count
        } else {
            secretLength = argument.prefix { !$0.isWhitespace }.count
        }
        let tail = argument.dropFirst(secretLength)
        return String(leading) + String(verb) + String(gap) + redaction + String(tail)
    }
}
