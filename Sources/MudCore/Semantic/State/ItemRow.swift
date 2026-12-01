import Foundation

/// The eight-field item row Aardwolf sends in `{invdata}`, `{eqdata}`,
/// `{invitem}`, `{keyring}` and `{vault}` (S0b item 4, #84;
/// `docs/plans/S0B_ITEM4_PROPOSAL.md` §5), parsed in one pass over the bytes:
///
/// ```
/// objectid,flags,itemname,level,type,unique,wear-loc,timer
/// 3629436877,NKMGH,a @YBag of @RAardwolf@w,201,11,1,-1,-1
/// ```
///
/// Names never contain commas (123,368 recorded rows, none did), so the
/// first two fields are read from the left, the last five from the right,
/// and the name is what lies between. Leading whitespace is allowed, as
/// keyring and vault rows have it. The fields accept what Inventory
/// Serials' regex accepted before this: flags are word characters, the
/// name is non-empty, level and type are unsigned, unique is 0 or 1, and
/// wear slot and timer may be negative.
public enum ItemRow {
    /// The item `text` describes, or `nil` when it isn't a row.
    public static func parse(_ text: String) -> Item? {
        parse(bytes: text.utf8[...])
    }

    /// The row after a tag-line marker: `{invitem}3867179136,,…`.
    static func parse(afterMarkerIn text: String) -> Item? {
        let utf8 = text.utf8
        guard let close = utf8.firstIndex(of: UInt8(ascii: "}")) else { return nil }
        return parse(bytes: utf8[utf8.index(after: close)...])
    }

    static func parse(bytes: Substring.UTF8View) -> Item? {
        var start = bytes.startIndex
        while start != bytes.endIndex, bytes[start] == space || bytes[start] == tab {
            bytes.formIndex(after: &start)
        }
        // Two commas from the left.
        guard let first = bytes[start...].firstIndex(of: comma) else { return nil }
        let afterFirst = bytes.index(after: first)
        guard let second = bytes[afterFirst...].firstIndex(of: comma) else { return nil }
        // Five from the right.
        var commas: [Substring.UTF8View.Index] = []
        commas.reserveCapacity(5)
        var index = bytes.endIndex
        while commas.count < 5, index > second {
            bytes.formIndex(before: &index)
            if bytes[index] == comma { commas.append(index) }
        }
        guard commas.count == 5, commas[4] > bytes.index(after: second) else { return nil }
        let nameRange = bytes.index(after: second)..<commas[4]
        guard let objectID = unsigned(bytes[start..<first]),
              isWord(bytes[afterFirst..<second]),
              let level = unsigned(bytes[bytes.index(after: commas[4])..<commas[3]]),
              let type = unsigned(bytes[bytes.index(after: commas[3])..<commas[2]]),
              let unique = unsigned(bytes[bytes.index(after: commas[2])..<commas[1]]), unique <= 1,
              let slot = signed(bytes[bytes.index(after: commas[1])..<commas[0]]),
              let timer = signed(bytes[bytes.index(after: commas[0])...])
        else { return nil }
        return Item(
            objectID: objectID,
            flags: String(Substring(bytes[afterFirst..<second])),
            name: String(Substring(bytes[nameRange])),
            level: level,
            type: ItemType(rawValue: type),
            isUnique: unique == 1,
            wearSlot: slot < 0 ? nil : WearSlot(rawValue: slot),
            timer: timer < 0 ? nil : timer
        )
    }

    private static let comma = UInt8(ascii: ",")
    private static let space = UInt8(ascii: " ")
    private static let tab = UInt8(ascii: "\t")

    /// One or more ASCII digits.
    static func unsigned(_ bytes: Substring.UTF8View.SubSequence) -> Int? {
        guard !bytes.isEmpty, bytes.count <= 18 else { return nil }
        var value = 0
        for byte in bytes {
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }

    /// Digits with an optional leading `-`.
    static func signed(_ bytes: Substring.UTF8View.SubSequence) -> Int? {
        guard bytes.first == UInt8(ascii: "-") else { return unsigned(bytes) }
        return unsigned(bytes.dropFirst()).map { -$0 }
    }

    /// Zero or more ASCII letters, digits or `_` (the regex's `\w*`).
    private static func isWord(_ bytes: Substring.UTF8View.SubSequence) -> Bool {
        bytes.allSatisfy { byte in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || byte == UInt8(ascii: "_")
        }
    }
}
