import Foundation
import Testing
import Core

@Suite("UserKeyMappingMerger")
struct UserKeyMappingMergerTests {
    private let capsToF19 = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f19)
    private let capsToF18 = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f18)
    private let capsToF17 = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f17)
    private let capsToF16 = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f16)
    private let externalF14 = KeyMappingEntry(src: HIDUsage.f14, dst: HIDUsage.f18)
    private let externalF15 = KeyMappingEntry(src: HIDUsage.f15, dst: HIDUsage.f19)
    private let hijackF19ToF17 = KeyMappingEntry(src: HIDUsage.f19, dst: HIDUsage.f17)

    @Test("Apply appends managed mapping and preserves every foreign mapping")
    func applyPreservesForeignMappings() {
        let existing = [externalF14, externalF15]
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: existing,
            managed: capsToF19,
            serviceRegistryID: 42,
            bootSessionUUID: "BOOT-A"
        )
        #expect(merged == [externalF14, externalF15, capsToF19])
        #expect(undo == MappingUndoRecord(
            bootSessionUUID: "BOOT-A",
            serviceRegistryID: 42,
            managedEntry: capsToF19,
            replacedEntries: [],
            didInsert: true
        ))
    }

    @Test("Apply replaces a conflicting source mapping and records it without duplicates")
    func applyReplacesExistingSourceMapping() {
        let existing = [externalF14, capsToF18, externalF15]
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: existing,
            managed: capsToF19,
            serviceRegistryID: 7,
            bootSessionUUID: "BOOT-B"
        )
        #expect(merged == [externalF14, capsToF19, externalF15])
        #expect(merged.filter { $0.src == HIDUsage.capsLock }.count == 1)
        #expect(undo.replacedEntries == [capsToF18])
        #expect(undo.didInsert == true)
        #expect(undo.managedEntry == capsToF19)
        #expect(undo.serviceRegistryID == 7)
    }

    @Test("H1: Pre-existing identical Caps Lock -> F19 mapping does not claim ownership and survives restore")
    func preExistingIdenticalMappingNotOwnedAndPreservedOnExit() {
        let existing = [externalF14, capsToF19, externalF15]
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: existing,
            managed: capsToF19,
            serviceRegistryID: 101,
            bootSessionUUID: "BOOT-H1"
        )
        #expect(merged == existing)
        #expect(undo.didInsert == false)
        #expect(undo.replacedEntries.isEmpty)

        // On pause or app termination, CapSnap MUST NOT delete the user's pre-existing Caps Lock -> F19 mapping.
        let restored = UserKeyMappingMerger.restore(
            current: merged,
            undo: undo,
            currentBootSessionUUID: "BOOT-H1"
        )
        #expect(restored == existing)
        #expect(restored.contains(capsToF19))
    }

    @Test("H1: Multiple mappings sharing the same source key are all backed up and restored in exact original order")
    func multipleSameSourceMappingsBackedUpAndRestoredInOrder() throws {
        let existing = [externalF14, capsToF18, externalF15, capsToF17, capsToF16]
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: existing,
            managed: capsToF19,
            serviceRegistryID: 202,
            bootSessionUUID: "BOOT-MULTI"
        )

        #expect(merged == [externalF14, capsToF19, externalF15])
        #expect(undo.didInsert == true)
        #expect(undo.replacedEntries == [capsToF18, capsToF17, capsToF16])

        // Verify Codable persistence preserves relative positions as well as order.
        let encoded = try JSONEncoder().encode(undo)
        let decodedUndo = try JSONDecoder().decode(MappingUndoRecord.self, from: encoded)

        let restored = UserKeyMappingMerger.restore(
            current: merged,
            undo: decodedUndo,
            currentBootSessionUUID: "BOOT-MULTI"
        )
        #expect(restored == existing)
    }

    @Test("Apply is idempotent when the managed mapping already exists")
    func applyIsIdempotent() {
        let existing = [externalF14]
        let first = UserKeyMappingMerger.apply(
            existing: existing,
            managed: capsToF19,
            serviceRegistryID: 1,
            bootSessionUUID: "BOOT-C"
        )
        #expect(first.undo.didInsert == true)

        let second = UserKeyMappingMerger.apply(
            existing: first.merged,
            managed: capsToF19,
            serviceRegistryID: 1,
            bootSessionUUID: "BOOT-C"
        )
        #expect(second.merged == first.merged)
        #expect(second.undo.replacedEntries.isEmpty)
        #expect(second.undo.didInsert == false)
        #expect(second.merged.filter { $0.src == HIDUsage.capsLock }.count == 1)
    }

    @Test("Restore removes managed mapping and preserves user additions and foreign mappings")
    func restorePreservesForeignAndAddedMappings() {
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: [externalF14, capsToF18],
            managed: capsToF19,
            serviceRegistryID: 9,
            bootSessionUUID: "BOOT-D"
        )
        let addedLater = KeyMappingEntry(src: HIDUsage.f16, dst: HIDUsage.f17)
        let current = merged + [addedLater]
        let restored = UserKeyMappingMerger.restore(
            current: current,
            undo: undo,
            currentBootSessionUUID: "BOOT-D"
        )
        #expect(restored == [externalF14, capsToF18, addedLater])
    }

    @Test("Restore drops stale undo records from an earlier boot session")
    func restoreIgnoresStaleBootSession() {
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: [externalF14],
            managed: capsToF19,
            serviceRegistryID: 9,
            bootSessionUUID: "BOOT-OLD"
        )
        let restored = UserKeyMappingMerger.restore(
            current: merged,
            undo: undo,
            currentBootSessionUUID: "BOOT-NEW"
        )
        #expect(restored == merged)
    }

    @Test("Restore leaves current mappings untouched when managed entry is absent")
    func restoreRequiresManagedEntryPresent() {
        let undo = MappingUndoRecord(
            bootSessionUUID: "BOOT-E",
            serviceRegistryID: 3,
            managedEntry: capsToF19,
            replacedEntries: [capsToF18],
            didInsert: true
        )
        let current = [externalF14, capsToF18]
        let restored = UserKeyMappingMerger.restore(
            current: current,
            undo: undo,
            currentBootSessionUUID: "BOOT-E"
        )
        #expect(restored == current)
    }

    @Test("Restore removes managed mapping when there was no replaced entry")
    func restoreRemovesManagedWithoutReplacement() {
        let (merged, undo) = UserKeyMappingMerger.apply(
            existing: [externalF14],
            managed: capsToF19,
            serviceRegistryID: 5,
            bootSessionUUID: "BOOT-F"
        )
        let restored = UserKeyMappingMerger.restore(
            current: merged,
            undo: undo,
            currentBootSessionUUID: "BOOT-F"
        )
        #expect(restored == [externalF14])
    }

    @Test("H4: Self-heal disposition allows reset or expected mappings and suspends on external user changes")
    func selfHealDispositionProtectsExternalUserChanges() {
        // 1. Hardware reset to empty [] -> allowed
        #expect(
            UserKeyMappingMerger.evaluateSelfHealDisposition(
                current: [externalF14],
                desiredManaged: capsToF19,
                previousManaged: capsToF19
            ) == .applyAllowed
        )

        // 2. Expected mapping still active -> allowed
        #expect(
            UserKeyMappingMerger.evaluateSelfHealDisposition(
                current: [externalF14, capsToF19],
                desiredManaged: capsToF19,
                previousManaged: capsToF19
            ) == .applyAllowed
        )

        // 3. External user changed Caps Lock -> F17 -> suspend!
        #expect(
            UserKeyMappingMerger.evaluateSelfHealDisposition(
                current: [capsToF17],
                desiredManaged: capsToF19,
                previousManaged: capsToF19
            ) == .suspendForExternalModification(conflictingEntries: [capsToF17])
        )

        // 4. External user remapped target key F19 -> F17 -> suspend!
        #expect(
            UserKeyMappingMerger.evaluateSelfHealDisposition(
                current: [capsToF19, hijackF19ToF17],
                desiredManaged: capsToF19,
                previousManaged: capsToF19
            ) == .suspendForExternalModification(conflictingEntries: [hijackF19ToF17])
        )

        // 5. Screen-lock temporary restoration of authorized replaced entry -> allowed on unlock
        #expect(
            UserKeyMappingMerger.evaluateSelfHealDisposition(
                current: [capsToF18],
                desiredManaged: capsToF19,
                previousManaged: nil,
                authorizedReplacedEntries: [capsToF18]
            ) == .applyAllowed
        )
    }

    @Test("Legacy MappingUndoRecord JSON with single replacedEntry decodes cleanly")
    func legacyUndoJsonCompatibility() throws {
        let legacyJSON = """
        {
          "bootSessionUUID": "BOOT-LEGACY",
          "serviceRegistryID": 88,
          "managedEntry": { "src": \(HIDUsage.capsLock), "dst": \(HIDUsage.f19) },
          "replacedEntry": { "src": \(HIDUsage.capsLock), "dst": \(HIDUsage.f18) }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(MappingUndoRecord.self, from: legacyJSON)
        #expect(decoded.replacedEntries == [capsToF18])
        #expect(decoded.didInsert == true)
    }

    @Test("H1: Reapplying on an already-managed service preserves initial replacedEntries and original restore positions")
    func reapplyWhileManagedPreservesInitialReplacedEntriesAndPositions() throws {
        let initial = [externalF14, capsToF18, externalF15, capsToF17]
        let first = UserKeyMappingMerger.apply(
            existing: initial,
            managed: capsToF19,
            serviceRegistryID: 303,
            bootSessionUUID: "BOOT-REAPPLY"
        )
        #expect(first.merged == [externalF14, capsToF19, externalF15])
        #expect(first.undo.replacedEntries == [capsToF18, capsToF17])
        #expect(first.undo.didInsert == true)

        // 1. Reapplying after a volatile reset wiped Caps Lock from live mappings keeps index 1 and offsets [0, 2].
        let afterVolatileReset = UserKeyMappingMerger.apply(
            existing: [externalF14, externalF15],
            managed: capsToF19,
            serviceRegistryID: 303,
            bootSessionUUID: "BOOT-REAPPLY",
            previousUndo: first.undo
        )
        #expect(afterVolatileReset.merged == [externalF14, capsToF19, externalF15])
        #expect(afterVolatileReset.undo.replacedEntries == [capsToF18, capsToF17])
        #expect(afterVolatileReset.undo.didInsert == true)

        // 2. Switching managed target key (F19 -> F16) and overriding a transient entry still preserves initial backup.
        let switchedAndOverridden = UserKeyMappingMerger.apply(
            existing: [externalF14, externalF15, KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f13)],
            managed: capsToF16,
            serviceRegistryID: 303,
            bootSessionUUID: "BOOT-REAPPLY",
            previousUndo: afterVolatileReset.undo
        )
        #expect(switchedAndOverridden.merged == [externalF14, capsToF16, externalF15])
        #expect(switchedAndOverridden.undo.replacedEntries == [capsToF18, capsToF17])
        #expect(switchedAndOverridden.undo.didInsert == true)

        // 3. Codable persistence round-trip + preservingOriginalBackup merge restores exact original array.
        let persistedData = try JSONEncoder().encode(switchedAndOverridden.undo)
        let decodedUndo = try JSONDecoder().decode(MappingUndoRecord.self, from: persistedData)
            .preservingOriginalBackup(from: first.undo)

        let restored = UserKeyMappingMerger.restore(
            current: switchedAndOverridden.merged,
            undo: decodedUndo,
            currentBootSessionUUID: "BOOT-REAPPLY"
        )
        #expect(restored == initial)
    }
}
