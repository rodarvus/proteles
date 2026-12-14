@testable import MudCore
import Testing

/// iPad hardware keys reach the user's key layers as the Mac's key codes
/// (I4, #98).
@Suite("HIDKeyMap")
struct HIDKeyMapTests {
    @Test("Letters and digits map to their ANSI key codes")
    func lettersAndDigits() {
        #expect(HIDKeyMap.keyCode(hidUsage: 0x04) == 0) // a
        #expect(HIDKeyMap.keyCode(hidUsage: 0x16) == 1) // s
        #expect(HIDKeyMap.keyCode(hidUsage: 0x11) == 45) // n
        #expect(HIDKeyMap.keyCode(hidUsage: 0x1D) == 6) // z
        #expect(HIDKeyMap.keyCode(hidUsage: 0x1E) == 18) // 1
        #expect(HIDKeyMap.keyCode(hidUsage: 0x27) == 29) // 0
    }

    @Test("The keypad maps to the keypad codes and is marked as keypad")
    func keypad() throws {
        let eight = try #require(HIDKeyMap.keyChord(hidUsage: 0x60, modifiers: []))
        #expect(eight.keyCode == KeyCode.keypad8)
        #expect(eight.isKeypad)
        #expect(HIDKeyMap.keyCode(hidUsage: 0x62) == KeyCode.keypad0)
        #expect(HIDKeyMap.keyCode(hidUsage: 0x57) == KeyCode.keypadPlus)
        #expect(HIDKeyMap.keyCode(hidUsage: 0x63) == KeyCode.keypadDecimal)
    }

    @Test("Every default keypad binding is reachable from a HID key")
    func defaultKeypadReachable() {
        let reachable = Set((0...0xFF).compactMap { HIDKeyMap.keyCode(hidUsage: $0) })
        for macro in MacroEngine.defaultNavigationMacros() {
            #expect(reachable.contains(macro.chord.keyCode))
        }
    }

    @Test("Function keys are marked; modifiers carry through")
    func functionKeys() throws {
        let f1 = try #require(HIDKeyMap.keyChord(hidUsage: 0x3A, modifiers: [.command]))
        #expect(f1.keyCode == KeyCode.f1)
        #expect(f1.isFunctionKey)
        #expect(f1.modifiers == [.command])
        #expect(HIDKeyMap.keyCode(hidUsage: 0x45) == KeyCode.f12)
    }

    @Test("Arrows and editing keys; unknown usages are nil")
    func others() {
        #expect(HIDKeyMap.keyCode(hidUsage: 0x52) == 126) // up
        #expect(HIDKeyMap.keyCode(hidUsage: 0x50) == 123) // left
        #expect(HIDKeyMap.keyCode(hidUsage: 0x28) == 36) // return
        #expect(HIDKeyMap.keyCode(hidUsage: 0x00) == nil)
        #expect(HIDKeyMap.keyCode(hidUsage: 0xE0) == nil) // left control alone
    }
}
