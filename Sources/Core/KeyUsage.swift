/// Platform-independent HID usage constants and function key metadata.
public enum HIDUsage {
    public static let noEvent: UInt64 = 0x700000000
    public static let capsLock: UInt64 = 0x700000039
    public static let f13: UInt64 = 0x700000068
    public static let f14: UInt64 = 0x700000069
    public static let f15: UInt64 = 0x70000006A
    public static let f16: UInt64 = 0x70000006B
    public static let f17: UInt64 = 0x70000006C
    public static let f18: UInt64 = 0x70000006D
    public static let f19: UInt64 = 0x70000006E
}

/// Function keys eligible to drive the synthetic language-switch hotkey.
///
/// Declaration order is the selection priority. F14/F15 are reserved for
/// brightness shortcuts and F20 is not emitted by the target hardware.
public enum TargetFunctionKey: String, CaseIterable, Codable, Hashable, Sendable {
    case f19
    case f18
    case f17
    case f16
    case f13

    public var hidUsage: UInt64 {
        switch self {
        case .f19: return HIDUsage.f19
        case .f18: return HIDUsage.f18
        case .f17: return HIDUsage.f17
        case .f16: return HIDUsage.f16
        case .f13: return HIDUsage.f13
        }
    }

    public var virtualKeyCode: UInt16 {
        switch self {
        case .f19: return 80
        case .f18: return 79
        case .f17: return 64
        case .f16: return 106
        case .f13: return 105
        }
    }

    public var symbolicModifiers: Int { 0x800000 }

    public var displayName: String {
        switch self {
        case .f19: return "F19"
        case .f18: return "F18"
        case .f17: return "F17"
        case .f16: return "F16"
        case .f13: return "F13"
        }
    }
}

/// A single HID-to-HID key remapping entry.
public struct KeyMappingEntry: Equatable, Hashable, Codable, Sendable {
    public var src: UInt64
    public var dst: UInt64

    public init(src: UInt64, dst: UInt64) {
        self.src = src
        self.dst = dst
    }
}
