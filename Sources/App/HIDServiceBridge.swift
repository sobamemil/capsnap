import AppKit
import CHIDSystem
import Core
import CoreGraphics
import Darwin
import Foundation
import IOKit

@MainActor
final class HIDServiceBridge {
    struct ConflictHardwareInputs: Sendable {
        var modifierMappedCapsLockDevices: [String]
        var karabinerDaemonRunning: Bool
        var karabinerVirtualKeyboardPresent: Bool
        var runningCompetingApps: [String]
        var foreignCapsLockUserMappings: [KeyMappingEntry]
        var suspendedExternalMappingDevices: [String]
        var hasStaleByHostCapsLockResidue: Bool
    }

    struct ApplyOutcome: Sendable {
        var detectedKeyboardCount: Int
        var appliedCount: Int
        var failedCount: Int
        var suspendedDevices: [String]
        var enumerationFailed: Bool
        var undoRecords: [MappingUndoRecord]
    }

    private struct LocalKeyboardDescriptor {
        var service: IOHIDServiceClient
        var registryID: UInt64
        var productName: String
        var vendorID: Int?
        var productID: Int?
    }

    private enum KeyboardEnumerationResult {
        case success(
            keyboards: [LocalKeyboardDescriptor],
            kernelRegistryIDs: Set<UInt64>,
            karabinerDetected: Bool
        )
        case failure
    }

    private static let iohidSystemClass = "IOHIDSystem"
    private static let iohidParamConnectType: UInt32 = 1
    private static let iohidCapsLockSelector: Int32 = 1

    private static let srcKey = "HIDKeyboardModifierMappingSrc"
    private static let dstKey = "HIDKeyboardModifierMappingDst"
    private static let modifierMappingKeyPrefix = "com.apple.keyboard.modifiermapping."

    private(set) var activeUndoRecords: [UInt64: MappingUndoRecord] = [:]
    private(set) var unconfirmedRestoreRecords: [UInt64: MappingUndoRecord] = [:]
    private var preExistingForeignMappings: [UInt64: [KeyMappingEntry]] = [:]
    private var baselineForeignTargetSourceMappings: [UInt64: Set<KeyMappingEntry>] = [:]
    private var authorizedReplacedByDevice: [UInt64: [KeyMappingEntry]] = [:]
    private var suspendedExternalDevices: [UInt64: String] = [:]
    private var externalConflictEntriesByDevice: [UInt64: [KeyMappingEntry]] = [:]

    // MARK: - Apply & Restore Managed UserKeyMapping

    func mergePersistedUndoRecords(
        _ persisted: [MappingUndoRecord],
        currentBootSessionUUID: String
    ) {
        unconfirmedRestoreRecords = unconfirmedRestoreRecords.filter {
            $0.value.bootSessionUUID == currentBootSessionUUID && $0.value.didInsert
        }
        for record in persisted where record.bootSessionUUID == currentBootSessionUUID && record.didInsert {
            let regID = record.serviceRegistryID
            if let active = activeUndoRecords[regID], active.bootSessionUUID == currentBootSessionUUID {
                activeUndoRecords[regID] = active.preservingOriginalBackup(from: record)
            } else if let pending = unconfirmedRestoreRecords[regID] {
                unconfirmedRestoreRecords[regID] = pending.preservingOriginalBackup(from: record)
            } else {
                unconfirmedRestoreRecords[regID] = record
            }
            if let preserved = activeUndoRecords[regID] ?? unconfirmedRestoreRecords[regID],
               !preserved.replacedEntries.isEmpty,
               authorizedReplacedByDevice[regID] == nil {
                authorizedReplacedByDevice[regID] = preserved.replacedEntries
            }
        }
    }

    @discardableResult
    func applyManagedMapping(
        targetKey: TargetFunctionKey,
        bootSessionUUID: String,
        manualUserOverride: Bool = false,
        persistUndoRecords: ([MappingUndoRecord]) -> Void = { _ in }
    ) -> ApplyOutcome {
        unconfirmedRestoreRecords = unconfirmedRestoreRecords.filter {
            $0.value.bootSessionUUID == bootSessionUUID && $0.value.didInsert
        }

        guard let client = createEventSystemClient() else {
            return ApplyOutcome(
                detectedKeyboardCount: 0,
                appliedCount: 0,
                failedCount: 0,
                suspendedDevices: Array(suspendedExternalDevices.values).sorted(),
                enumerationFailed: true,
                undoRecords: persistedOwnedUndos(bootSessionUUID: bootSessionUUID)
            )
        }

        let enumeration = copyLocalKeyboards(using: client)
        let keyboards: [LocalKeyboardDescriptor]
        let kernelRegistryIDs: Set<UInt64>
        switch enumeration {
        case .failure:
            // H2: Do not prune or wipe existing undo records on enumeration failure.
            return ApplyOutcome(
                detectedKeyboardCount: 0,
                appliedCount: 0,
                failedCount: 0,
                suspendedDevices: Array(suspendedExternalDevices.values).sorted(),
                enumerationFailed: true,
                undoRecords: persistedOwnedUndos(bootSessionUUID: bootSessionUUID)
            )
        case .success(let enumeratedKeyboards, let enumeratedKernelIDs, _):
            keyboards = enumeratedKeyboards
            kernelRegistryIDs = enumeratedKernelIDs
        }

        let managedEntry = KeyMappingEntry(src: HIDUsage.capsLock, dst: targetKey.hidUsage)
        var seenIDs = Set<UInt64>()
        var appliedCount = 0
        var failedCount = 0

        for keyboard in keyboards {
            let regID = keyboard.registryID
            seenIDs.insert(regID)

            if manualUserOverride {
                suspendedExternalDevices.removeValue(forKey: regID)
                externalConflictEntriesByDevice.removeValue(forKey: regID)
            }

            let currentMappings = readUserKeyMappings(from: keyboard.service)
            let activeForBoot = (activeUndoRecords[regID]?.bootSessionUUID == bootSessionUUID)
                ? activeUndoRecords[regID]
                : nil
            let pendingForBoot = (unconfirmedRestoreRecords[regID]?.bootSessionUUID == bootSessionUUID)
                ? unconfirmedRestoreRecords[regID]
                : nil
            let existingUndo: MappingUndoRecord?
            if let activeForBoot, let pendingForBoot {
                existingUndo = activeForBoot.preservingOriginalBackup(from: pendingForBoot)
            } else {
                existingUndo = activeForBoot ?? pendingForBoot
            }

            // H4: During automatic apply / self-healing, never clobber an external user modification.
            if !manualUserOverride {
                if suspendedExternalDevices[regID] != nil {
                    continue
                }

                let disposition = UserKeyMappingMerger.evaluateSelfHealDisposition(
                    current: currentMappings,
                    desiredManaged: managedEntry,
                    previousManaged: existingUndo?.managedEntry,
                    authorizedReplacedEntries: authorizedReplacedByDevice[regID] ?? [],
                    baselineTargetSourceMappings: baselineForeignTargetSourceMappings[regID] ?? []
                )
                if case .suspendForExternalModification(let conflictingEntries) = disposition {
                    suspendedExternalDevices[regID] = keyboard.productName
                    externalConflictEntriesByDevice[regID] = conflictingEntries
                    if let existingUndo, !currentMappings.contains(existingUndo.managedEntry) {
                        activeUndoRecords.removeValue(forKey: regID)
                        unconfirmedRestoreRecords.removeValue(forKey: regID)
                        persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))
                    }
                    continue
                }
            }

            if let existingUndo {
                let liveCapsEntries = currentMappings.filter { $0.src == HIDUsage.capsLock }
                if existingUndo.managedEntry == managedEntry && liveCapsEntries == [managedEntry] {
                    activeUndoRecords[regID] = existingUndo
                    unconfirmedRestoreRecords.removeValue(forKey: regID)
                    if !existingUndo.replacedEntries.isEmpty {
                        authorizedReplacedByDevice[regID] = existingUndo.replacedEntries
                    }
                    appliedCount += 1
                    continue
                }

                let (merged, newUndo) = UserKeyMappingMerger.apply(
                    existing: currentMappings,
                    managed: managedEntry,
                    serviceRegistryID: regID,
                    bootSessionUUID: bootSessionUUID,
                    previousUndo: existingUndo
                )

                if merged == currentMappings {
                    activeUndoRecords[regID] = newUndo
                    unconfirmedRestoreRecords.removeValue(forKey: regID)
                    if !newUndo.replacedEntries.isEmpty {
                        authorizedReplacedByDevice[regID] = newUndo.replacedEntries
                    }
                    persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))
                    appliedCount += 1
                    continue
                }

                // H2: Persist undo record BEFORE writing to IOKit HID service.
                let previousActiveUndo = activeUndoRecords[regID]
                let previousPendingUndo = unconfirmedRestoreRecords[regID]
                activeUndoRecords[regID] = newUndo
                unconfirmedRestoreRecords.removeValue(forKey: regID)
                if !newUndo.replacedEntries.isEmpty {
                    authorizedReplacedByDevice[regID] = newUndo.replacedEntries
                }
                persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))

                if writeAndVerifyUserKeyMappings(merged, to: keyboard.service) {
                    appliedCount += 1
                } else {
                    failedCount += 1
                    let liveAfterFailure = readUserKeyMappings(from: keyboard.service)
                    if liveAfterFailure == currentMappings && !liveAfterFailure.contains(managedEntry) {
                        activeUndoRecords[regID] = previousActiveUndo
                        unconfirmedRestoreRecords[regID] = previousPendingUndo
                        persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))
                    }
                }
            } else {
                // First time touching this keyboard service in this active session.
                let allTargetUsages = Set(TargetFunctionKey.allCases.map(\.hidUsage))
                let foreignBeforeApply = currentMappings.filter { entry in
                    entry.src == HIDUsage.capsLock
                        || entry.dst == HIDUsage.capsLock
                        || allTargetUsages.contains(entry.src)
                        || allTargetUsages.contains(entry.dst)
                }
                if !foreignBeforeApply.isEmpty {
                    preExistingForeignMappings[regID] = foreignBeforeApply
                    let targetSrcSet = Set(foreignBeforeApply.filter {
                        $0.src != HIDUsage.capsLock && allTargetUsages.contains($0.src)
                    })
                    if !targetSrcSet.isEmpty {
                        baselineForeignTargetSourceMappings[regID] = targetSrcSet
                    }
                } else {
                    preExistingForeignMappings.removeValue(forKey: regID)
                    baselineForeignTargetSourceMappings.removeValue(forKey: regID)
                }

                let (merged, undo) = UserKeyMappingMerger.apply(
                    existing: currentMappings,
                    managed: managedEntry,
                    serviceRegistryID: regID,
                    bootSessionUUID: bootSessionUUID
                )

                // H1: Identical pre-existing mapping -> do not claim ownership or write.
                if !undo.didInsert {
                    activeUndoRecords[regID] = undo
                    persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))
                    appliedCount += 1
                    continue
                }

                // H2: Persist undo record BEFORE writing to IOKit HID service.
                activeUndoRecords[regID] = undo
                if !undo.replacedEntries.isEmpty {
                    authorizedReplacedByDevice[regID] = undo.replacedEntries
                }
                persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))

                if writeAndVerifyUserKeyMappings(merged, to: keyboard.service) {
                    appliedCount += 1
                } else {
                    failedCount += 1
                    let liveAfterFailure = readUserKeyMappings(from: keyboard.service)
                    if liveAfterFailure == currentMappings && !liveAfterFailure.contains(managedEntry) {
                        activeUndoRecords.removeValue(forKey: regID)
                        persistUndoRecords(persistedOwnedUndos(bootSessionUUID: bootSessionUUID))
                    }
                }
            }
        }

        // H2: Retain owned undo records for services that remain live in kernel IORegistry.
        for (regID, active) in activeUndoRecords where !seenIDs.contains(regID) {
            if kernelRegistryIDs.contains(regID),
               active.bootSessionUUID == bootSessionUUID,
               active.didInsert {
                if let earlier = unconfirmedRestoreRecords[regID] {
                    unconfirmedRestoreRecords[regID] = active.preservingOriginalBackup(from: earlier)
                } else {
                    unconfirmedRestoreRecords[regID] = active
                }
            }
        }

        activeUndoRecords = activeUndoRecords.filter { seenIDs.contains($0.key) }
        unconfirmedRestoreRecords = unconfirmedRestoreRecords.filter {
            kernelRegistryIDs.contains($0.key)
                && $0.value.bootSessionUUID == bootSessionUUID
                && $0.value.didInsert
        }
        let retainedIDs = seenIDs.union(unconfirmedRestoreRecords.keys)
        preExistingForeignMappings = preExistingForeignMappings.filter { retainedIDs.contains($0.key) }
        baselineForeignTargetSourceMappings = baselineForeignTargetSourceMappings.filter { retainedIDs.contains($0.key) }
        authorizedReplacedByDevice = authorizedReplacedByDevice.filter { retainedIDs.contains($0.key) }
        suspendedExternalDevices = suspendedExternalDevices.filter { seenIDs.contains($0.key) }
        externalConflictEntriesByDevice = externalConflictEntriesByDevice.filter { seenIDs.contains($0.key) }

        let finalOwnedUndos = persistedOwnedUndos(bootSessionUUID: bootSessionUUID)
        persistUndoRecords(finalOwnedUndos)

        return ApplyOutcome(
            detectedKeyboardCount: keyboards.count,
            appliedCount: appliedCount,
            failedCount: failedCount,
            suspendedDevices: Array(suspendedExternalDevices.values).sorted(),
            enumerationFailed: false,
            undoRecords: finalOwnedUndos
        )
    }

    /// Restores currently managed mappings (merged with any persisted unconfirmed records) and returns unconfirmed records.
    @discardableResult
    func restoreManagedMappings(
        currentBootSessionUUID: String,
        mergingPersisted: [MappingUndoRecord] = [],
        preserveAuthorizedReplacedForResume: Bool = false
    ) -> [MappingUndoRecord] {
        mergePersistedUndoRecords(mergingPersisted, currentBootSessionUUID: currentBootSessionUUID)
        let records = persistedOwnedUndos(bootSessionUUID: currentBootSessionUUID)
        let remaining = restoreAllMappings(
            from: records,
            currentBootSessionUUID: currentBootSessionUUID
        )
        let remainingByID = Dictionary(
            remaining.map { ($0.serviceRegistryID, $0) },
            uniquingKeysWith: { earlier, latest in latest.preservingOriginalBackup(from: earlier) }
        )
        activeUndoRecords = remainingByID
        unconfirmedRestoreRecords = remainingByID
        if !preserveAuthorizedReplacedForResume {
            authorizedReplacedByDevice = authorizedReplacedByDevice.filter { remainingByID[$0.key] != nil }
            suspendedExternalDevices.removeAll()
            externalConflictEntriesByDevice.removeAll()
        }
        return remaining
    }

    /// Restores the given undo records, retaining any unconfirmed records in bridge memory, and returns them.
    @discardableResult
    func restoreAllMappings(
        from records: [MappingUndoRecord],
        currentBootSessionUUID: String
    ) -> [MappingUndoRecord] {
        mergePersistedUndoRecords(records, currentBootSessionUUID: currentBootSessionUUID)
        let actionableRecords = persistedOwnedUndos(bootSessionUUID: currentBootSessionUUID)
        guard !actionableRecords.isEmpty else {
            unconfirmedRestoreRecords.removeAll()
            return []
        }
        guard let client = createEventSystemClient() else {
            return actionableRecords
        }

        let enumeration = copyLocalKeyboards(using: client)
        let keyboards: [LocalKeyboardDescriptor]
        let kernelRegistryIDs: Set<UInt64>
        switch enumeration {
        case .failure:
            // H2: Enumeration failed -> preserve all actionable undo records in memory and return them.
            return actionableRecords
        case .success(let enumeratedKeyboards, let enumeratedKernelIDs, _):
            keyboards = enumeratedKeyboards
            kernelRegistryIDs = enumeratedKernelIDs
        }

        let recordsByID = Dictionary(
            actionableRecords.map { ($0.serviceRegistryID, $0) },
            uniquingKeysWith: { earlier, latest in latest.preservingOriginalBackup(from: earlier) }
        )
        let keyboardsByID = Dictionary(
            keyboards.map { ($0.registryID, $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var unconfirmedByID: [UInt64: MappingUndoRecord] = [:]

        for (regID, undo) in recordsByID {
            guard let keyboard = keyboardsByID[regID] else {
                if kernelRegistryIDs.contains(regID) {
                    unconfirmedByID[regID] = undo
                }
                continue
            }
            let current = readUserKeyMappings(from: keyboard.service)
            let restored = UserKeyMappingMerger.restore(
                current: current,
                undo: undo,
                currentBootSessionUUID: currentBootSessionUUID
            )
            if restored == current {
                continue
            }
            if !writeAndVerifyUserKeyMappings(restored, to: keyboard.service) {
                unconfirmedByID[regID] = undo
            }
        }

        unconfirmedRestoreRecords = unconfirmedByID
        for regID in recordsByID.keys where unconfirmedByID[regID] == nil {
            activeUndoRecords.removeValue(forKey: regID)
        }
        return unconfirmedByID.values.sorted { $0.serviceRegistryID < $1.serviceRegistryID }
    }

    func persistedOwnedUndos(bootSessionUUID: String? = nil) -> [MappingUndoRecord] {
        var combined: [UInt64: MappingUndoRecord] = [:]
        for (regID, pending) in unconfirmedRestoreRecords where pending.didInsert {
            if let bootSessionUUID, pending.bootSessionUUID != bootSessionUUID {
                continue
            }
            combined[regID] = pending
        }
        for (regID, active) in activeUndoRecords where active.didInsert {
            if let bootSessionUUID, active.bootSessionUUID != bootSessionUUID {
                continue
            }
            if let earlier = combined[regID] {
                combined[regID] = active.preservingOriginalBackup(from: earlier)
            } else {
                combined[regID] = active
            }
        }
        return combined.values.sorted { $0.serviceRegistryID < $1.serviceRegistryID }
    }

    /// Function-key virtual key codes currently consumed as the destination of a local
    /// keyboard's `UserKeyMapping` (for example Apple media keys mapped to F16/F17/F18).
    /// CapSnap's own managed Caps Lock entry is excluded so it never occupies itself.
    func occupiedFunctionKeyCodesFromUserKeyMappings(bootSessionUUID: String? = nil) -> Set<UInt16> {
        let keyCodeByUsage = Dictionary(
            uniqueKeysWithValues: TargetFunctionKey.allCases.map { ($0.hidUsage, $0.virtualKeyCode) }
        )
        guard let client = createEventSystemClient(),
              case .success(let keyboards, _, _) = copyLocalKeyboards(using: client) else {
            return []
        }

        var occupied = Set<UInt16>()
        for keyboard in keyboards {
            let undo = activeUndoRecords[keyboard.registryID]
                ?? unconfirmedRestoreRecords[keyboard.registryID]
            let ownedManaged: KeyMappingEntry? = {
                guard let undo else { return nil }
                if let bootSessionUUID, undo.bootSessionUUID != bootSessionUUID {
                    return nil
                }
                return undo.managedEntry
            }()

            for entry in readUserKeyMappings(from: keyboard.service) {
                if entry == ownedManaged { continue }
                if let keyCode = keyCodeByUsage[entry.dst] {
                    occupied.insert(keyCode)
                }
            }
        }
        return occupied
    }

    /// Safely removes only Caps Lock modifier-mapping entries from ByHost
    /// `com.apple.keyboard.modifiermapping.*` keys when no live HID keyboard reports an active
    /// `HIDKeyboardModifierMappingPairs` Caps Lock remap (for example FOCD residue).
    @discardableResult
    func clearCapsLockModifierMapping() -> Bool {
        guard let client = createEventSystemClient(),
              case .success(let keyboards, _, _) = copyLocalKeyboards(using: client) else {
            return false
        }
        guard !keyboards.contains(where: { serviceHasCapsLockModifierMapping($0.service) }) else {
            return false
        }

        var didChange = false
        let prefix = Self.modifierMappingKeyPrefix

        if let keyList = CFPreferencesCopyKeyList(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String] {
            for key in keyList where key.hasPrefix(prefix) {
                guard let pairs = CFPreferencesCopyValue(
                    key as CFString,
                    kCFPreferencesAnyApplication,
                    kCFPreferencesCurrentUser,
                    kCFPreferencesCurrentHost
                ) as? [[String: Any]] else {
                    continue
                }
                let remaining = removingCapsLockEntries(from: pairs)
                guard remaining.count != pairs.count else { continue }

                if remaining.isEmpty {
                    CFPreferencesSetValue(
                        key as CFString,
                        nil,
                        kCFPreferencesAnyApplication,
                        kCFPreferencesCurrentUser,
                        kCFPreferencesCurrentHost
                    )
                } else {
                    let serialized = remaining.map { pair -> NSDictionary in
                        var filtered: [String: Any] = [:]
                        if let src = pair[Self.srcKey] { filtered[Self.srcKey] = src }
                        if let dst = pair[Self.dstKey] { filtered[Self.dstKey] = dst }
                        for (field, value) in pair where field != Self.srcKey && field != Self.dstKey {
                            filtered[field] = value
                        }
                        return filtered as NSDictionary
                    }
                    CFPreferencesSetValue(
                        key as CFString,
                        serialized as CFArray,
                        kCFPreferencesAnyApplication,
                        kCFPreferencesCurrentUser,
                        kCFPreferencesCurrentHost
                    )
                }
                didChange = true
            }
        }

        // Also clean legacy standalone ByHost plist files for the same keys when present.
        didChange = clearStandaloneByHostModifierFiles() || didChange

        if didChange {
            _ = CFPreferencesSynchronize(
                kCFPreferencesAnyApplication,
                kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost
            )
        }

        return !byHostHasCapsLockModifierEntry()
    }

    private func clearStandaloneByHostModifierFiles() -> Bool {
        let prefix = Self.modifierMappingKeyPrefix
        let byHostDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/ByHost", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: byHostDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }

        var didChange = false
        for url in files {
            let filename = url.lastPathComponent
            guard filename.hasPrefix(prefix), filename.hasSuffix(".plist") else { continue }
            guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else { continue }

            var updatedDict = dict
            var fileChanged = false
            for (key, value) in dict {
                guard let pairs = value as? [[String: Any]] else { continue }
                let remaining = removingCapsLockEntries(from: pairs)
                guard remaining.count != pairs.count else { continue }
                updatedDict[key] = remaining
                fileChanged = true
            }
            guard fileChanged else { continue }

            if let data = try? PropertyListSerialization.data(
                fromPropertyList: updatedDict,
                format: .binary,
                options: 0
            ) {
                if (try? data.write(to: url, options: .atomic)) != nil {
                    didChange = true
                }
            }
        }
        return didChange
    }

    private func byHostHasCapsLockModifierEntry() -> Bool {
        let prefix = Self.modifierMappingKeyPrefix
        if let keyList = CFPreferencesCopyKeyList(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String] {
            for key in keyList where key.hasPrefix(prefix) {
                guard let pairs = CFPreferencesCopyValue(
                    key as CFString,
                    kCFPreferencesAnyApplication,
                    kCFPreferencesCurrentUser,
                    kCFPreferencesCurrentHost
                ) as? [[String: Any]] else {
                    continue
                }
                if pairsContainCapsLockRemap(pairs) {
                    return true
                }
            }
        }
        return false
    }

    private func removingCapsLockEntries(from pairs: [[String: Any]]) -> [[String: Any]] {
        pairs.filter { pair in
            guard let entry = parseMappingPair(pair) else { return true }
            return entry.src != HIDUsage.capsLock
        }
    }

    // MARK: - Hardware Caps Lock State

    func readHardwareCapsLockState() -> Bool {
        let cgState = CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
        if cgState {
            return true
        }
        guard let client = createEventSystemClient() else {
            return false
        }
        guard case .success(let keyboards, _, _) = copyLocalKeyboards(using: client) else {
            return false
        }
        for keyboard in keyboards {
            if let prop = copyServiceProperty(keyboard.service, key: "HIDCapsLockState"),
               let number = prop as? NSNumber,
               number.boolValue {
                return true
            }
        }
        return false
    }

    @discardableResult
    func setHardwareCapsLockState(_ state: Bool) -> Bool {
        var globalSucceeded = false

        // 1. Set global IOHIDSystem modifier lock state.
        let matching = IOServiceMatching(Self.iohidSystemClass)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        if service != IO_OBJECT_NULL {
            defer { IOObjectRelease(service) }
            var connect: io_connect_t = IO_OBJECT_NULL
            let openResult = IOServiceOpen(
                service,
                mach_task_self_,
                Self.iohidParamConnectType,
                &connect
            )
            if openResult == KERN_SUCCESS, connect != IO_OBJECT_NULL {
                defer { IOServiceClose(connect) }
                let kr = IOHIDSetModifierLockState(connect, Self.iohidCapsLockSelector, state)
                globalSucceeded = (kr == KERN_SUCCESS)
            }
        }

        // 2. Synchronize per-service HIDCapsLockState across all local kernel keyboards.
        var serviceSuccessCount = 0
        if let client = createEventSystemClient(),
           case .success(let keyboards, _, _) = copyLocalKeyboards(using: client) {
            let cfBool: CFBoolean = state ? kCFBooleanTrue : kCFBooleanFalse
            for keyboard in keyboards {
                let ok = IOHIDServiceClientSetProperty(
                    keyboard.service,
                    "HIDCapsLockState" as CFString,
                    cfBool
                )
                if ok {
                    serviceSuccessCount += 1
                }
            }
        }

        return globalSucceeded || serviceSuccessCount > 0
    }

    // MARK: - Conflict Snapshot Collection

    func collectConflictInputs(
        targetKeys: [TargetFunctionKey],
        bootSessionUUID: String
    ) -> ConflictHardwareInputs {
        var modifierDevices: [String] = []
        var modifierDevicesSeen = Set<String>()
        var foreignMappings: [KeyMappingEntry] = []
        var foreignMappingsSeen = Set<KeyMappingEntry>()
        var karabinerVirtualPresent = isKarabinerVirtualKeyboardInRegistry()
        var liveHasCapsLockModifierRemap = false

        let watchedTargetUsages = Set(targetKeys.map(\.hidUsage))
        func isConflictCandidate(_ entry: KeyMappingEntry) -> Bool {
            entry.src == HIDUsage.capsLock || watchedTargetUsages.contains(entry.dst)
        }

        func recordModifierDevice(_ name: String) {
            if modifierDevicesSeen.insert(name).inserted {
                modifierDevices.append(name)
            }
        }

        func recordForeignMapping(_ entry: KeyMappingEntry) {
            if foreignMappingsSeen.insert(entry).inserted {
                foreignMappings.append(entry)
            }
        }

        var connectedVIDPIDToName: [String: String] = [:]

        if let client = createEventSystemClient(),
           case .success(let keyboards, _, let sawKarabinerService) = copyLocalKeyboards(using: client) {
            if sawKarabinerService {
                karabinerVirtualPresent = true
            }

            for keyboard in keyboards {
                if let vid = keyboard.vendorID, let pid = keyboard.productID {
                    connectedVIDPIDToName["\(vid)-\(pid)"] = keyboard.productName
                }

                // 1. Live HIDKeyboardModifierMappingPairs check
                if serviceHasCapsLockModifierMapping(keyboard.service) {
                    liveHasCapsLockModifierRemap = true
                    recordModifierDevice(keyboard.productName)
                }

                // 2. Foreign UserKeyMapping check (excluding our own inserted undo entry)
                let undo = activeUndoRecords[keyboard.registryID]
                let activeOwnedManaged: KeyMappingEntry? = (undo?.bootSessionUUID == bootSessionUUID && undo?.didInsert == true)
                    ? undo?.managedEntry
                    : nil
                let preExisting = preExistingForeignMappings[keyboard.registryID] ?? []

                for entry in preExisting where isConflictCandidate(entry) {
                    recordForeignMapping(entry)
                }

                for replaced in undo?.replacedEntries ?? [] where isConflictCandidate(replaced) {
                    recordForeignMapping(replaced)
                }

                for conflictEntry in externalConflictEntriesByDevice[keyboard.registryID] ?? []
                    where isConflictCandidate(conflictEntry) {
                    recordForeignMapping(conflictEntry)
                }

                let liveUserMappings = readUserKeyMappings(from: keyboard.service)
                for entry in liveUserMappings {
                    if entry == activeOwnedManaged && !preExisting.contains(entry) {
                        continue
                    }
                    if isConflictCandidate(entry) {
                        recordForeignMapping(entry)
                    }
                }
            }
        }

        // 3. ByHost com.apple.keyboard.modifiermapping.* inspection
        let byHostInspection = inspectByHostModifierMappings(
            connectedVIDPIDToName: connectedVIDPIDToName
        )
        for deviceName in byHostInspection.devices {
            recordModifierDevice(deviceName)
        }

        return ConflictHardwareInputs(
            modifierMappedCapsLockDevices: modifierDevices,
            karabinerDaemonRunning: isKarabinerGrabberRunning(),
            karabinerVirtualKeyboardPresent: karabinerVirtualPresent,
            runningCompetingApps: detectRunningCompetingApps(),
            foreignCapsLockUserMappings: foreignMappings,
            suspendedExternalMappingDevices: Array(suspendedExternalDevices.values).sorted(),
            hasStaleByHostCapsLockResidue: !liveHasCapsLockModifierRemap
                && byHostInspection.hasCapsLockToNoEventResidue
        )
    }

    // MARK: - Private IOKit / CHIDSystem Helpers

    private func createEventSystemClient() -> IOHIDEventSystemClient? {
        IOHIDEventSystemClientCreate(kCFAllocatorDefault)?.takeRetainedValue()
    }

    private func copyLocalKeyboards(
        using client: IOHIDEventSystemClient
    ) -> KeyboardEnumerationResult {
        guard let kernelIDs = fetchKernelHIDEventServiceRegistryIDs(),
              let servicesArray = IOHIDEventSystemClientCopyServices(client) else {
            return .failure
        }

        if kernelIDs.isEmpty {
            return .success(keyboards: [], kernelRegistryIDs: kernelIDs, karabinerDetected: false)
        }

        let count = CFArrayGetCount(servicesArray)
        var keyboards: [LocalKeyboardDescriptor] = []
        var karabinerDetected = false

        for index in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(servicesArray, index) else { continue }
            let service = Unmanaged<IOHIDServiceClient>.fromOpaque(rawPtr).takeUnretainedValue()

            let product = (copyServiceProperty(service, key: "Product") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if isKarabinerProductName(product) {
                karabinerDetected = true
                continue
            }

            let rawRegObj = IOHIDServiceClientGetRegistryID(service)
            guard unsafeBitCast(rawRegObj, to: UInt.self) != 0,
                  let regNum = rawRegObj as? NSNumber else {
                continue
            }
            let registryID = regNum.uint64Value

            // Must belong to a local kernel IOHIDEventService (excludes Universal Control remote hidd services).
            guard kernelIDs.contains(registryID) else {
                continue
            }

            // Must be Generic Desktop (1) / Keyboard (6) (excludes Apple media / consumer control services).
            guard let usagePage = (copyServiceProperty(service, key: "PrimaryUsagePage") as? NSNumber)?.intValue,
                  let usage = (copyServiceProperty(service, key: "PrimaryUsage") as? NSNumber)?.intValue,
                  usagePage == 1,
                  usage == 6 else {
                continue
            }

            let vendorID = (copyServiceProperty(service, key: "VendorID") as? NSNumber)?.intValue
            let productID = (copyServiceProperty(service, key: "ProductID") as? NSNumber)?.intValue
            let displayName = product.isEmpty ? "Keyboard (\(registryID))" : product

            keyboards.append(LocalKeyboardDescriptor(
                service: service,
                registryID: registryID,
                productName: displayName,
                vendorID: vendorID,
                productID: productID
            ))
        }

        return .success(
            keyboards: keyboards,
            kernelRegistryIDs: kernelIDs,
            karabinerDetected: karabinerDetected
        )
    }

    /// Returns `nil` when IORegistry enumeration itself fails, or a (possibly empty) set on success.
    private func fetchKernelHIDEventServiceRegistryIDs() -> Set<UInt64>? {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        let kr = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOHIDEventService"),
            &iterator
        )
        guard kr == KERN_SUCCESS, iterator != IO_OBJECT_NULL else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var ids = Set<UInt64>()
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(entry) }

            var entryID: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(entry, &entryID) == KERN_SUCCESS {
                ids.insert(entryID)
            }
        }
        return ids
    }

    private func copyServiceProperty(_ service: IOHIDServiceClient, key: String) -> AnyObject? {
        IOHIDServiceClientCopyProperty(service, key as CFString)
    }

    private func readUserKeyMappings(from service: IOHIDServiceClient) -> [KeyMappingEntry] {
        guard let raw = copyServiceProperty(service, key: "UserKeyMapping") as? [[String: Any]] else {
            return []
        }
        return parseMappingPairs(raw)
    }

    private func writeAndVerifyUserKeyMappings(
        _ entries: [KeyMappingEntry],
        to service: IOHIDServiceClient
    ) -> Bool {
        guard writeUserKeyMappings(entries, to: service) else {
            return false
        }
        let readBack = readUserKeyMappings(from: service)
        return readBack == entries
    }

    private func writeUserKeyMappings(
        _ entries: [KeyMappingEntry],
        to service: IOHIDServiceClient
    ) -> Bool {
        let serialized: [NSDictionary] = entries.map { entry in
            [
                Self.srcKey: NSNumber(value: entry.src),
                Self.dstKey: NSNumber(value: entry.dst),
            ]
        }
        return IOHIDServiceClientSetProperty(
            service,
            "UserKeyMapping" as CFString,
            serialized as CFArray
        )
    }

    private func parseMappingPairs(_ pairs: [[String: Any]]) -> [KeyMappingEntry] {
        var entries: [KeyMappingEntry] = []
        entries.reserveCapacity(pairs.count)
        for pair in pairs {
            if let entry = parseMappingPair(pair) {
                entries.append(entry)
            }
        }
        return entries
    }

    private func parseMappingPair(_ pair: [String: Any]) -> KeyMappingEntry? {
        guard let srcNum = pair[Self.srcKey] as? NSNumber,
              let dstNum = pair[Self.dstKey] as? NSNumber else {
            return nil
        }
        let src = UInt64(bitPattern: srcNum.int64Value)
        let dst = UInt64(bitPattern: dstNum.int64Value)
        return KeyMappingEntry(src: src, dst: dst)
    }

    // MARK: - Conflict Detection Helpers

    private func serviceHasCapsLockModifierMapping(_ service: IOHIDServiceClient) -> Bool {
        guard let pairs = copyServiceProperty(service, key: "HIDKeyboardModifierMappingPairs") as? [[String: Any]] else {
            return false
        }
        return pairsContainCapsLockRemap(pairs)
    }

    private func pairsContainCapsLockRemap(_ pairs: [[String: Any]]) -> Bool {
        for entry in parseMappingPairs(pairs) {
            if entry.src == HIDUsage.capsLock && entry.dst != HIDUsage.capsLock {
                return true
            }
        }
        return false
    }

    private func inspectByHostModifierMappings(
        connectedVIDPIDToName: [String: String]
    ) -> (devices: [String], hasCapsLockToNoEventResidue: Bool) {
        var matchedDevices: [String] = []
        var hasCapsLockToNoEventResidue = false
        let prefix = Self.modifierMappingKeyPrefix

        func inspectMappingKey(_ key: String, pairs: [[String: Any]]) {
            guard key.hasPrefix(prefix) else { return }
            if parseMappingPairs(pairs).contains(where: {
                $0.src == HIDUsage.capsLock && $0.dst == HIDUsage.noEvent
            }) {
                hasCapsLockToNoEventResidue = true
            }
            guard pairsContainCapsLockRemap(pairs) else { return }
            let suffix = String(key.dropFirst(prefix.count))
            if suffix.hasPrefix("0-0-") || suffix == "0-0" {
                matchedDevices.append("전체 키보드 (시스템 보조 키)")
                return
            }
            let parts = suffix.split(separator: "-")
            if parts.count >= 2 {
                let vidPid = "\(parts[0])-\(parts[1])"
                if let connectedName = connectedVIDPIDToName[vidPid] {
                    matchedDevices.append(connectedName)
                }
            }
        }

        // 1. Check ByHost GlobalPreferences keys
        if let keyList = CFPreferencesCopyKeyList(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String] {
            for key in keyList where key.hasPrefix(prefix) {
                if let pairs = CFPreferencesCopyValue(
                    key as CFString,
                    kCFPreferencesAnyApplication,
                    kCFPreferencesCurrentUser,
                    kCFPreferencesCurrentHost
                ) as? [[String: Any]] {
                    inspectMappingKey(key, pairs: pairs)
                }
            }
        }

        // 2. Check standalone ByHost plist files if present
        let byHostDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/ByHost", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(
            at: byHostDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for url in files {
                let filename = url.lastPathComponent
                guard filename.hasPrefix(prefix), filename.hasSuffix(".plist") else { continue }
                guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else { continue }
                for (key, value) in dict {
                    if let pairs = value as? [[String: Any]] {
                        let effectiveKey = key.hasPrefix(prefix) ? key : filename
                        inspectMappingKey(effectiveKey, pairs: pairs)
                    }
                }
            }
        }

        return (matchedDevices, hasCapsLockToNoEventResidue)
    }

    private func isKarabinerProductName(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        let lower = name.lowercased()
        return lower.contains("karabiner") && lower.contains("virtualhidkeyboard")
    }

    private func isKarabinerVirtualKeyboardInRegistry() -> Bool {
        for className in ["IOHIDEventService", "IOHIDDevice"] {
            var iterator: io_iterator_t = IO_OBJECT_NULL
            let kr = IOServiceGetMatchingServices(
                kIOMainPortDefault,
                IOServiceMatching(className),
                &iterator
            )
            guard kr == KERN_SUCCESS, iterator != IO_OBJECT_NULL else { continue }
            defer { IOObjectRelease(iterator) }

            while true {
                let entry = IOIteratorNext(iterator)
                if entry == IO_OBJECT_NULL { break }
                defer { IOObjectRelease(entry) }

                if let prop = IORegistryEntryCreateCFProperty(
                    entry,
                    "Product" as CFString,
                    kCFAllocatorDefault,
                    0
                )?.takeRetainedValue() as? String,
                   isKarabinerProductName(prop) {
                    return true
                }
            }
        }
        return false
    }

    private func isKarabinerGrabberRunning() -> Bool {
        // 1. Check via libproc proc_listallpids + proc_name
        let estimatedCount = proc_listallpids(nil, 0)
        if estimatedCount > 0 {
            let capacity = Int(estimatedCount) + 64
            var pids = [pid_t](repeating: 0, count: capacity)
            let byteSize = Int32(capacity * MemoryLayout<pid_t>.stride)
            let filledBytes = pids.withUnsafeMutableBytes { rawBuf -> Int32 in
                guard let base = rawBuf.baseAddress else { return 0 }
                return proc_listallpids(base, byteSize)
            }
            if filledBytes > 0 {
                let count = min(Int(filledBytes), capacity)
                var nameBuffer = [CChar](repeating: 0, count: 256)
                for index in 0..<count {
                    let pid = pids[index]
                    guard pid > 0 else { continue }
                    let nameLen = nameBuffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
                        guard let base = ptr.baseAddress else { return 0 }
                        return proc_name(pid, base, UInt32(ptr.count))
                    }
                    if nameLen > 0 {
                        let utf8 = nameBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                        let procName = String(decoding: utf8, as: UTF8.self)
                        if procName == "karabiner_grabber" || procName.hasPrefix("karabiner_grabbe") {
                            return true
                        }
                    }
                }
            }
        }

        // 2. Fallback via sysctl KERN_PROC_ALL
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var bufferSize: Int = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &bufferSize, nil, 0) == 0,
              bufferSize > 0 else {
            return false
        }
        let stride = MemoryLayout<kinfo_proc>.stride
        let count = bufferSize / stride + 16
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: count)
        var actualSize = count * stride
        let result = procs.withUnsafeMutableBytes { rawBuf -> Int32 in
            guard let base = rawBuf.baseAddress else { return -1 }
            return sysctl(&mib, UInt32(mib.count), base, &actualSize, nil, 0)
        }
        guard result == 0 else { return false }

        let actualCount = actualSize / stride
        for index in 0..<actualCount {
            let commTuple = procs[index].kp_proc.p_comm
            let comm = withUnsafeBytes(of: commTuple) { raw -> String in
                let prefix = raw.prefix { $0 != 0 }
                return String(decoding: prefix, as: UTF8.self)
            }
            if comm.hasPrefix("karabiner_grabbe") {
                return true
            }
        }
        return false
    }

    private func detectRunningCompetingApps() -> [String] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let knownNames: [(token: String, displayName: String)] = [
            ("focd", "FOCD"),
            ("gksdud", "gksdud"),
            ("keystone", "Keystone"),
            ("hangulkeychanger", "HangulKeyChanger"),
            ("hankey", "HanKey"),
            ("kawa", "Kawa"),
        ]

        var detected: [String] = []
        var seen = Set<String>()

        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != myPID else { continue }
            let bundleID = (app.bundleIdentifier ?? "").lowercased()
            if bundleID == "app.sobalabs.capsnap" { continue }
            if bundleID.hasPrefix("com.google.keystone") { continue }

            let localized = (app.localizedName ?? "").lowercased()
            let execName = (app.executableURL?.deletingPathExtension().lastPathComponent ?? "").lowercased()

            for candidate in knownNames {
                let matchesName = localized == candidate.token
                    || execName == candidate.token
                    || bundleID.hasSuffix(".\(candidate.token)")
                if matchesName, seen.insert(candidate.displayName).inserted {
                    detected.append(candidate.displayName)
                }
            }
        }

        return detected
    }
}
