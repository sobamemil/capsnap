import Foundation

/// Symbolic hotkey slots used for previous/next input source selection.
public enum SymbolicHotKeySlot: Int, Codable, Hashable, Sendable {
    case selectPrevious = 60
    case selectNext = 61
}

/// A symbolic hotkey specification stored in the system preferences domain.
public struct SymbolicHotKeySpec: Equatable, Codable, Hashable, Sendable {
    public var enabled: Bool
    public var charCode: Int
    public var keyCode: Int
    public var modifiers: Int

    public init(enabled: Bool, charCode: Int, keyCode: Int, modifiers: Int) {
        self.enabled = enabled
        self.charCode = charCode
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// Backup of a slot's original value (including lossless raw plist dictionary data) paired with the value CapSnap wrote.
public struct SymbolicHotKeyBackup: Equatable, Codable, Hashable, Sendable {
    public var slot: SymbolicHotKeySlot
    public var original: SymbolicHotKeySpec?
    public var written: SymbolicHotKeySpec
    public var originalRawPlist: Data?

    public init(
        slot: SymbolicHotKeySlot,
        original: SymbolicHotKeySpec?,
        written: SymbolicHotKeySpec,
        originalRawPlist: Data? = nil
    ) {
        self.slot = slot
        self.original = original
        self.written = written
        self.originalRawPlist = originalRawPlist
    }
}

/// Pure planner for symbolic hotkey apply/restore decisions.
public enum SymbolicHotKeyPlanner {
    public static let noCharCode = 65535

    public static func spec(for key: TargetFunctionKey) -> SymbolicHotKeySpec {
        SymbolicHotKeySpec(
            enabled: true,
            charCode: noCharCode,
            keyCode: Int(key.virtualKeyCode),
            modifiers: key.symbolicModifiers
        )
    }

    public static func planApply(
        slot: SymbolicHotKeySlot,
        existing: SymbolicHotKeySpec?,
        targetKey: TargetFunctionKey,
        originalRawPlist: Data? = nil
    ) -> (spec: SymbolicHotKeySpec, backup: SymbolicHotKeyBackup) {
        let newSpec = spec(for: targetKey)
        let backup = SymbolicHotKeyBackup(
            slot: slot,
            original: existing,
            written: newSpec,
            originalRawPlist: originalRawPlist
        )
        return (newSpec, backup)
    }

    public static func planRestore(
        currentLive: SymbolicHotKeySpec?,
        backup: SymbolicHotKeyBackup
    ) -> SymbolicHotKeySpec? {
        guard currentLive == backup.written else {
            return nil
        }
        return backup.original
    }
}
