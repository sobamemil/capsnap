import Foundation
import Testing
import Core

@Suite("SymbolicHotKeyPlanner")
struct SymbolicHotKeyPlannerTests {
    @Test("Slot raw values match input source symbolic hotkey IDs")
    func slotRawValues() {
        #expect(SymbolicHotKeySlot.selectPrevious.rawValue == 60)
        #expect(SymbolicHotKeySlot.selectNext.rawValue == 61)
    }

    @Test("Generated specs use F-key virtual key codes and symbolic modifier mask")
    func generatedSpecs() {
        for key in TargetFunctionKey.allCases {
            let spec = SymbolicHotKeyPlanner.spec(for: key)
            #expect(spec == SymbolicHotKeySpec(
                enabled: true,
                charCode: 65535,
                keyCode: Int(key.virtualKeyCode),
                modifiers: 8388608
            ))
            #expect(spec.modifiers == 0x800000)
        }
    }

    @Test("Plan apply captures the existing slot and optional raw plist data as backup")
    func planApplyWithExistingAndRawPlist() throws {
        let existing = SymbolicHotKeySpec(enabled: true, charCode: 0, keyCode: 49, modifiers: 1048576)
        let originalDict: [String: Any] = [
            "enabled": true,
            "customVendorMetadata": "preserve-me",
            "value": [
                "type": "standard",
                "parameters": [0, 49, 1048576],
                "extraNestedField": 42,
            ] as [String: Any],
        ]
        let rawData = try PropertyListSerialization.data(
            fromPropertyList: originalDict,
            format: .binary,
            options: 0
        )

        let (spec, backup) = SymbolicHotKeyPlanner.planApply(
            slot: .selectNext,
            existing: existing,
            targetKey: .f17,
            originalRawPlist: rawData
        )
        #expect(spec == SymbolicHotKeyPlanner.spec(for: .f17))
        #expect(backup == SymbolicHotKeyBackup(
            slot: .selectNext,
            original: existing,
            written: spec,
            originalRawPlist: rawData
        ))

        let encoded = try JSONEncoder().encode(backup)
        let decoded = try JSONDecoder().decode(SymbolicHotKeyBackup.self, from: encoded)
        #expect(decoded == backup)

        let restoredDict = try PropertyListSerialization.propertyList(
            from: #require(decoded.originalRawPlist),
            options: [],
            format: nil
        ) as? [String: Any]
        #expect(restoredDict?["customVendorMetadata"] as? String == "preserve-me")
        let nested = restoredDict?["value"] as? [String: Any]
        #expect(nested?["extraNestedField"] as? Int == 42)
    }

    @Test("Plan apply records nil original for an absent slot")
    func planApplyWithoutExisting() {
        let (spec, backup) = SymbolicHotKeyPlanner.planApply(
            slot: .selectPrevious,
            existing: nil,
            targetKey: .f13
        )
        #expect(backup.original == nil)
        #expect(backup.originalRawPlist == nil)
        #expect(backup.written == spec)
        #expect(backup.slot == .selectPrevious)
    }

    @Test("Plan restore returns original only while live value still matches written value")
    func planRestoreMatchingLiveValue() {
        let original = SymbolicHotKeySpec(enabled: false, charCode: 0, keyCode: 1, modifiers: 0)
        let (spec, backup) = SymbolicHotKeyPlanner.planApply(
            slot: .selectPrevious,
            existing: original,
            targetKey: .f19
        )
        #expect(SymbolicHotKeyPlanner.planRestore(currentLive: spec, backup: backup) == original)
    }

    @Test("Plan restore respects manual user changes by returning nil")
    func planRestoreRespectsUserChange() {
        let original = SymbolicHotKeySpec(enabled: false, charCode: 0, keyCode: 1, modifiers: 0)
        let (_, backup) = SymbolicHotKeyPlanner.planApply(
            slot: .selectNext,
            existing: original,
            targetKey: .f19
        )
        let userChanged = SymbolicHotKeySpec(enabled: true, charCode: 65535, keyCode: 80, modifiers: 0)
        #expect(SymbolicHotKeyPlanner.planRestore(currentLive: userChanged, backup: backup) == nil)
        #expect(SymbolicHotKeyPlanner.planRestore(currentLive: nil, backup: backup) == nil)
    }

    @Test("Plan restore returns nil when original was absent and live matches written")
    func planRestoreAbsentOriginal() {
        let (spec, backup) = SymbolicHotKeyPlanner.planApply(
            slot: .selectNext,
            existing: nil,
            targetKey: .f16
        )
        #expect(SymbolicHotKeyPlanner.planRestore(currentLive: spec, backup: backup) == nil)
    }

    @Test("Factory defaults for slots 60 and 61 match macOS Control+Space and Control+Option+Space")
    func factoryDefaults() {
        let slot60 = SymbolicHotKeySpec(
            enabled: true,
            charCode: 32,
            keyCode: 49,
            modifiers: 262144
        )
        let slot61 = SymbolicHotKeySpec(
            enabled: true,
            charCode: 32,
            keyCode: 49,
            modifiers: 786432
        )
        #expect(SymbolicHotKeyPlanner.isFactoryDefault(slot: .selectPrevious, spec: slot60))
        #expect(SymbolicHotKeyPlanner.isFactoryDefault(slot: .selectNext, spec: slot61))
        #expect(!SymbolicHotKeyPlanner.isFactoryDefault(slot: .selectNext, spec: slot60))
        #expect(!SymbolicHotKeyPlanner.isFactoryDefault(slot: .selectPrevious, spec: slot61))

        let custom = SymbolicHotKeySpec(
            enabled: true,
            charCode: 107,
            keyCode: 40,
            modifiers: 1572864
        )
        #expect(!SymbolicHotKeyPlanner.isFactoryDefault(slot: .selectNext, spec: custom))
    }

    @Test("Factory defaults are not treated as occupied by another app")
    func factoryDefaultsNotOccupiedByOther() {
        for slot in [SymbolicHotKeySlot.selectPrevious, .selectNext] {
            let spec = SymbolicHotKeyPlanner.factoryDefaultSpec(for: slot)
            #expect(
                !SymbolicHotKeyPlanner.isOccupiedByOther(
                    slot: slot,
                    spec: spec,
                    isManagedByCapSnap: false
                )
            )
        }
    }

    @Test("Custom shortcut on slot 61 is still treated as occupied by another app")
    func customShortcutStillOccupied() {
        let cmdOptK = SymbolicHotKeySpec(
            enabled: true,
            charCode: 107,
            keyCode: 40,
            modifiers: 1572864
        )
        #expect(
            SymbolicHotKeyPlanner.isOccupiedByOther(
                slot: .selectNext,
                spec: cmdOptK,
                isManagedByCapSnap: false
            )
        )
        #expect(
            !SymbolicHotKeyPlanner.isOccupiedByOther(
                slot: .selectNext,
                spec: cmdOptK,
                isManagedByCapSnap: true
            )
        )
    }

    @Test("Factory default slot is backed up as original and restored intact")
    func factoryDefaultBackupAndRestore() {
        let factory61 = SymbolicHotKeyPlanner.factoryDefaultSpec(for: .selectNext)
        let (written, backup) = SymbolicHotKeyPlanner.planApply(
            slot: .selectNext,
            existing: factory61,
            targetKey: .f19
        )
        #expect(backup.original == factory61)
        #expect(SymbolicHotKeyPlanner.planRestore(currentLive: written, backup: backup) == factory61)
    }
}
