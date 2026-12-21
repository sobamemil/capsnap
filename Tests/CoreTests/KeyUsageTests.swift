import Foundation
import Testing
import Core

@Suite("KeyUsage")
struct KeyUsageTests {
    @Test("HID usage constants match the USB HID page")
    func hidUsageConstants() {
        #expect(HIDUsage.noEvent == 0x700000000)
        #expect(HIDUsage.capsLock == 0x700000039)
        #expect(HIDUsage.f13 == 0x700000068)
        #expect(HIDUsage.f14 == 0x700000069)
        #expect(HIDUsage.f15 == 0x70000006A)
        #expect(HIDUsage.f16 == 0x70000006B)
        #expect(HIDUsage.f17 == 0x70000006C)
        #expect(HIDUsage.f18 == 0x70000006D)
        #expect(HIDUsage.f19 == 0x70000006E)
    }

    @Test("Target function keys follow priority order and exclude F14/F15/F20")
    func priorityOrder() {
        #expect(TargetFunctionKey.allCases == [.f19, .f18, .f17, .f16, .f13])
        let names = TargetFunctionKey.allCases.map(\.displayName)
        #expect(!names.contains("F14"))
        #expect(!names.contains("F15"))
        #expect(!names.contains("F20"))
    }

    @Test("Target function key metadata matches the symbolic hotkey requirements")
    func functionKeyMetadata() {
        let expected: [(TargetFunctionKey, UInt64, UInt16, String)] = [
            (.f19, 0x70000006E, 80, "F19"),
            (.f18, 0x70000006D, 79, "F18"),
            (.f17, 0x70000006C, 64, "F17"),
            (.f16, 0x70000006B, 106, "F16"),
            (.f13, 0x700000068, 105, "F13"),
        ]
        for (key, usage, keyCode, name) in expected {
            #expect(key.hidUsage == usage)
            #expect(key.virtualKeyCode == keyCode)
            #expect(key.symbolicModifiers == 0x800000)
            #expect(key.symbolicModifiers == 8388608)
            #expect(key.displayName == name)
        }
    }

    @Test("KeyMappingEntry round-trips through Codable and hashes by value")
    func keyMappingEntryValueSemantics() throws {
        let entry = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f19)
        let copy = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f19)
        #expect(entry == copy)
        #expect(Set([entry, copy]).count == 1)

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(KeyMappingEntry.self, from: data)
        #expect(decoded == entry)
    }
}
