import Foundation

/// One `{exits}` line, parsed: `{exits}[ Exits: north (east) south other ]`.
/// Compass words only, a closed door in parentheses, `other` for a custom
/// exit, `none` for no exits (S0b item 3 §2.2).
///
/// It arrives with every room look, so it is read from the UTF-8 bytes into
/// two bitmasks, one bit per compass direction in ``compassOrder``, with no
/// allocation (B6, `docs/plans/S0B_ITEM3_PROPOSAL.md` §8).
struct ExitsLine: Sendable, Equatable {
    /// The directions shown, and those shown closed.
    let shown: UInt16
    let closed: UInt16
    let other: Bool

    /// `room.info`'s keys in the game's order; bit `i` is `compassOrder[i]`.
    static let compassOrder = ["n", "e", "s", "w", "u", "d", "ne", "nw", "se", "sw"]
    static let compassWord = [
        "n": "north", "e": "east", "s": "south", "w": "west", "u": "up", "d": "down",
        "ne": "northeast", "nw": "northwest", "se": "southeast", "sw": "southwest"
    ]
    private static let wordBytes = compassOrder.map { Array(compassWord[$0, default: ""].utf8) }
    private static let prefix = Array("{exits}[ Exits: ".utf8)
    private static let suffix = Array(" ]".utf8)
    private static let otherBytes = Array("other".utf8)
    private static let noneBytes = Array("none".utf8)

    /// Whether the line shows the direction keyed `key`, and closed:
    /// `nil` when it isn't shown.
    func closed(_ key: String) -> Bool? {
        guard let index = Self.compassOrder.firstIndex(of: key), shown & (1 << index) != 0 else { return nil }
        return closed & (1 << index) != 0
    }

    /// The shown directions keyed as `room.info` keys them, each with whether
    /// its door is closed (for tests and the replay).
    var directions: [String: Bool] {
        var out: [String: Bool] = [:]
        for (index, key) in Self.compassOrder.enumerated() where shown & (1 << index) != 0 {
            out[key] = closed & (1 << index) != 0
        }
        return out
    }

    /// `nil` when the line isn't the tagged shape, or holds a word that is
    /// neither a compass direction, `other` nor `none`.
    static func parse(_ text: String) -> ExitsLine? {
        var text = text
        return text.withUTF8 { parse(bytes: $0) }
    }

    private static func parse(bytes: UnsafeBufferPointer<UInt8>) -> ExitsLine? {
        guard bytes.count >= prefix.count + suffix.count,
              bytes.starts(with: prefix), bytes[(bytes.count - suffix.count)...].elementsEqual(suffix)
        else { return nil }
        var shown: UInt16 = 0
        var closed: UInt16 = 0
        var other = false
        let body = bytes[prefix.count..<(bytes.count - suffix.count)]
        for token in body.split(separator: UInt8(ascii: " ")) {
            let isClosed = token.count > 2 && token.first == UInt8(ascii: "(") && token
                .last == UInt8(ascii: ")")
            let word = isClosed ? token.dropFirst().dropLast() : token
            if !isClosed, word.elementsEqual(noneBytes) { continue }
            if !isClosed, word.elementsEqual(otherBytes) {
                other = true
                continue
            }
            guard let index = wordBytes.firstIndex(where: { $0.elementsEqual(word) }) else { return nil }
            shown |= 1 << index
            if isClosed { closed |= 1 << index }
        }
        return ExitsLine(shown: shown, closed: closed, other: other)
    }

    /// Whether this line can be `room`'s: the same compass directions, or a
    /// room `room.info` can't map (it lists no exits to check against). A
    /// line that fails belongs to a room already left: when a run or a
    /// mobprog moves you on, every `room.info` comes before any room's text
    /// (§2.5).
    func fits(_ room: RoomInfo) -> Bool {
        room.num == -1 || shown == Self.mask(of: room)
    }

    /// `room.info`'s exits as a bitmask; a key that isn't a compass direction
    /// sets a bit no line can, so the line never fits.
    static func mask(of room: RoomInfo) -> UInt16 {
        var mask: UInt16 = 0
        for key in (room.exits ?? [:]).keys {
            guard let index = compassOrder.firstIndex(of: key.lowercased()) else { return .max }
            mask |= 1 << index
        }
        return mask
    }
}
