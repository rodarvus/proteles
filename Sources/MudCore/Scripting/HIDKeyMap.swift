/// Translates a hardware key as iOS reports it (a USB HID keyboard usage, the
/// raw value of UIKit's `UIKeyboardHIDUsage`) into the macOS virtual key code
/// a ``KeyChord`` stores, so the user's macros, keypad grid and button hotkeys
/// fire on an iPad's keyboard exactly as on the Mac (I4, #98).
///
/// Key codes are the Carbon `kVK_*` values (ANSI positions); HID usages are
/// from the USB HID Usage Tables, keyboard page 0x07. Keys with no Mac
/// equivalent, or that the Mac's key monitor never binds, map to `nil`.
public enum HIDKeyMap {
    /// The chord for a key press, or `nil` for a key the table doesn't know.
    public static func keyChord(hidUsage: Int, modifiers: KeyModifiers) -> KeyChord? {
        guard let code = keyCode(hidUsage: hidUsage) else { return nil }
        return KeyChord(
            keyCode: code,
            modifiers: modifiers,
            isKeypad: KeyCode.keypadSet.contains(code),
            isFunctionKey: KeyCode.functionKeySet.contains(code)
        )
    }

    /// The macOS key code for a HID usage, or `nil`.
    public static func keyCode(hidUsage: Int) -> UInt16? {
        switch hidUsage {
        case 0x04...0x1D: letters[hidUsage - 0x04]
        case 0x1E...0x27: digits[hidUsage - 0x1E]
        case 0x3A...0x45: functionKeys[hidUsage - 0x3A]
        case 0x59...0x61: keypadDigits[hidUsage - 0x59]
        default: others[hidUsage]
        }
    }

    /// a…z (HID 0x04–0x1D).
    private static let letters: [UInt16] = [
        0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46,
        45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6
    ]

    /// 1…9, 0 (HID 0x1E–0x27).
    private static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

    /// F1…F12 (HID 0x3A–0x45).
    private static let functionKeys: [UInt16] = [
        KeyCode.f1, KeyCode.f2, KeyCode.f3, KeyCode.f4, KeyCode.f5, KeyCode.f6,
        KeyCode.f7, KeyCode.f8, KeyCode.f9, KeyCode.f10, KeyCode.f11, KeyCode.f12
    ]

    /// Keypad 1…9 (HID 0x59–0x61).
    private static let keypadDigits: [UInt16] = [
        KeyCode.keypad1, KeyCode.keypad2, KeyCode.keypad3, KeyCode.keypad4, KeyCode.keypad5,
        KeyCode.keypad6, KeyCode.keypad7, KeyCode.keypad8, KeyCode.keypad9
    ]

    private static let others: [Int: UInt16] = [
        0x28: 36, // Return
        0x29: 53, // Escape
        0x2A: 51, // Delete (backspace)
        0x2B: 48, // Tab
        0x2C: 49, // Space
        0x2D: 27, // -
        0x2E: 24, // =
        0x2F: 33, // [
        0x30: 30, // ]
        0x31: 42, // backslash
        0x33: 41, // ;
        0x34: 39, // '
        0x35: 50, // `
        0x36: 43, // ,
        0x37: 47, // .
        0x38: 44, // /
        0x4A: 115, // Home
        0x4B: 116, // Page Up
        0x4C: 117, // Forward Delete
        0x4D: 119, // End
        0x4E: 121, // Page Down
        0x4F: 124, // Right
        0x50: 123, // Left
        0x51: 125, // Down
        0x52: 126, // Up
        0x53: KeyCode.keypadClear, // Num Lock / Clear
        0x54: KeyCode.keypadDivide,
        0x55: KeyCode.keypadMultiply,
        0x56: KeyCode.keypadMinus,
        0x57: KeyCode.keypadPlus,
        0x58: KeyCode.keypadEnter,
        0x62: KeyCode.keypad0,
        0x63: KeyCode.keypadDecimal,
        0x67: KeyCode.keypadEquals
    ]
}
