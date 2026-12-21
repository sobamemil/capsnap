import AppKit
import Core
import Darwin
import Foundation

private final class ProcessResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false

    func tryResume(_ continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        let shouldResume = !hasResumed
        hasResumed = true
        lock.unlock()
        if shouldResume {
            continuation.resume()
        }
    }
}

private actor ActivateSettingsRunner {
    private var pendingCount = 0
    private var isLoopRunning = false

    func schedule(
        executablePath: String,
        onAllFinished: @escaping @Sendable () -> Void
    ) {
        pendingCount += 1
        guard !isLoopRunning else { return }
        isLoopRunning = true

        Task.detached(priority: .utility) {
            await self.drainLoop(executablePath: executablePath, onAllFinished: onAllFinished)
        }
    }

    private func drainLoop(
        executablePath: String,
        onAllFinished: @escaping @Sendable () -> Void
    ) async {
        while pendingCount > 0 {
            pendingCount = 0
            await Self.runProcessWithTimeout(executablePath: executablePath)
        }
        isLoopRunning = false
        onAllFinished()
    }

    static func runProcessWithTimeout(executablePath: String) async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = ["-u", "-virtualSession"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = ProcessResumeGate()
            process.terminationHandler = { _ in
                gate.tryResume(continuation)
            }

            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                gate.tryResume(continuation)
                return
            }

            Task.detached(priority: .utility) {
                try? await Task.sleep(for: .milliseconds(1500))
                if process.isRunning {
                    process.terminate()
                }
                try? await Task.sleep(for: .milliseconds(200))
                gate.tryResume(continuation)
            }
        }
    }
}

@MainActor
final class SymbolicHotKeyBridge {
    struct ApplyOutcome: Sendable {
        var backups: [SymbolicHotKeyBackup]
        var succeeded: Bool
        var errorReason: String?
    }

    private enum PreferencesReadResult {
        case success([String: Any])
        case syncFailed
    }

    private enum SlotEntryState {
        case absent
        case parsed(spec: SymbolicHotKeySpec, rawPlist: Data?)
        case unparseable(rawPlist: Data?)
    }

    private static let domain: CFString = "com.apple.symbolichotkeys" as CFString
    private static let hotKeysKey: CFString = "AppleSymbolicHotKeys" as CFString
    private static let tisRomanSwitchKey: CFString = "TISRomanSwitchState" as CFString
    private static let activateSettingsPath =
        "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

    private static let activateRunner = ActivateSettingsRunner()

    private typealias CGSGetSymbolicHotKeyValueFn = @convention(c) (
        Int32,
        UnsafeMutableRawPointer?,
        UnsafeMutableRawPointer?,
        UnsafeMutableRawPointer?
    ) -> Int32

    private typealias CGSIsSymbolicHotKeyEnabledFn = @convention(c) (Int32) -> Bool

    private static let cgsGetValueFn: CGSGetSymbolicHotKeyValueFn? = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtldDefault, "CGSGetSymbolicHotKeyValue") else {
            return nil
        }
        return unsafeBitCast(sym, to: CGSGetSymbolicHotKeyValueFn.self)
    }()

    private static let cgsIsEnabledFn: CGSIsSymbolicHotKeyEnabledFn? = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtldDefault, "CGSIsSymbolicHotKeyEnabled") else {
            return nil
        }
        return unsafeBitCast(sym, to: CGSIsSymbolicHotKeyEnabledFn.self)
    }()

    private(set) var managedBackups: [SymbolicHotKeySlot: SymbolicHotKeyBackup] = [:]
    private(set) var isActivationInFlight: Bool = false
    var onActivationCompleted: (() -> Void)?

    // MARK: - Apply & Restore

    func mergePersistedBackups(_ persisted: [SymbolicHotKeyBackup]) {
        for backup in persisted {
            if let existing = managedBackups[backup.slot] {
                if existing.original == backup.written {
                    managedBackups[backup.slot] = SymbolicHotKeyBackup(
                        slot: backup.slot,
                        original: backup.original,
                        written: existing.written,
                        originalRawPlist: backup.originalRawPlist
                    )
                }
            } else {
                managedBackups[backup.slot] = backup
            }
        }
    }

    private func sortedManagedBackups() -> [SymbolicHotKeyBackup] {
        managedBackups.values.sorted { $0.slot.rawValue < $1.slot.rawValue }
    }

    @discardableResult
    func applyPlannedHotKey(
        slot: SymbolicHotKeySlot,
        targetKey: TargetFunctionKey,
        persistBackups: ([SymbolicHotKeyBackup]) -> Void = { _ in }
    ) -> ApplyOutcome {
        // Restore any previously managed slot that differs from the newly requested slot.
        let otherSlots = managedBackups.keys.filter { $0 != slot }
        if !otherSlots.isEmpty {
            let otherBackups = otherSlots.compactMap { managedBackups[$0] }
            let unconfirmed = restoreBackupsInternal(
                otherBackups,
                shouldActivate: false,
                forShutdown: false
            )
            let unconfirmedSlots = Set(unconfirmed.map(\.slot))
            for otherSlot in otherSlots where !unconfirmedSlots.contains(otherSlot) {
                managedBackups.removeValue(forKey: otherSlot)
            }
            persistBackups(sortedManagedBackups())
        }

        guard case .success(var root) = readAllSymbolicHotKeysResult() else {
            return ApplyOutcome(
                backups: sortedManagedBackups(),
                succeeded: false,
                errorReason: "시스템 단축키 설정(com.apple.symbolichotkeys)을 동기화할 수 없습니다."
            )
        }

        let slotState = inspectSlotState(slot, in: root)
        let currentPrefSpec: SymbolicHotKeySpec?
        let currentRawPlist: Data?

        switch slotState {
        case .unparseable:
            // M7: Never treat an unparseable existing raw entry as absent and never overwrite it.
            return ApplyOutcome(
                backups: sortedManagedBackups(),
                succeeded: false,
                errorReason: "단축키 슬롯 \(slot.rawValue)번이 비표준 포맷으로 설정되어 있어 원본 보존을 위해 덮어쓰지 않았습니다."
            )
        case .absent:
            currentPrefSpec = nil
            currentRawPlist = nil
        case .parsed(let spec, let rawPlist):
            currentPrefSpec = spec
            currentRawPlist = rawPlist
        }

        let desiredSpec = SymbolicHotKeyPlanner.spec(for: targetKey)

        if let existingBackup = managedBackups[slot] {
            if currentPrefSpec == desiredSpec && verifyLiveHotKeyMatches(slot: slot, expected: desiredSpec) {
                return ApplyOutcome(
                    backups: sortedManagedBackups(),
                    succeeded: true,
                    errorReason: nil
                )
            }

            let preservedOriginal: SymbolicHotKeySpec?
            let preservedRawPlist: Data?
            if currentPrefSpec == existingBackup.written {
                preservedOriginal = existingBackup.original
                preservedRawPlist = existingBackup.originalRawPlist
            } else {
                preservedOriginal = currentPrefSpec
                preservedRawPlist = currentRawPlist
            }

            let (newSpec, updatedBackup) = SymbolicHotKeyPlanner.planApply(
                slot: slot,
                existing: preservedOriginal,
                targetKey: targetKey,
                originalRawPlist: preservedRawPlist
            )

            // H2: Persist backup BEFORE mutating CFPreferences.
            let previousBackup = managedBackups[slot]
            managedBackups[slot] = updatedBackup
            persistBackups(sortedManagedBackups())

            root[String(slot.rawValue)] = serializeSlotSpec(newSpec)
            CFPreferencesSetAppValue(Self.hotKeysKey, root as CFDictionary, Self.domain)
            guard synchronizePreferences(), readSlotSpec(slot) == newSpec else {
                if readSlotSpec(slot) == currentPrefSpec && currentPrefSpec != newSpec {
                    managedBackups[slot] = previousBackup
                    persistBackups(sortedManagedBackups())
                }
                return ApplyOutcome(
                    backups: sortedManagedBackups(),
                    succeeded: false,
                    errorReason: "시스템 단축키 설정(CFPreferences) 저장 및 동기화에 실패했습니다."
                )
            }

            runActivateSettings()
            return ApplyOutcome(
                backups: sortedManagedBackups(),
                succeeded: true,
                errorReason: nil
            )
        } else {
            let (newSpec, backup) = SymbolicHotKeyPlanner.planApply(
                slot: slot,
                existing: currentPrefSpec,
                targetKey: targetKey,
                originalRawPlist: currentRawPlist
            )

            if currentPrefSpec == newSpec && verifyLiveHotKeyMatches(slot: slot, expected: newSpec) {
                // Slot already matches desired binding; preserve original raw dictionary in backup without rewriting.
                managedBackups[slot] = backup
                persistBackups(sortedManagedBackups())
                return ApplyOutcome(
                    backups: sortedManagedBackups(),
                    succeeded: true,
                    errorReason: nil
                )
            }

            // H2: Persist backup BEFORE mutating CFPreferences.
            managedBackups[slot] = backup
            persistBackups(sortedManagedBackups())

            root[String(slot.rawValue)] = serializeSlotSpec(newSpec)
            CFPreferencesSetAppValue(Self.hotKeysKey, root as CFDictionary, Self.domain)
            guard synchronizePreferences(), readSlotSpec(slot) == newSpec else {
                if readSlotSpec(slot) == currentPrefSpec && currentPrefSpec != newSpec {
                    managedBackups.removeValue(forKey: slot)
                    persistBackups(sortedManagedBackups())
                }
                return ApplyOutcome(
                    backups: sortedManagedBackups(),
                    succeeded: false,
                    errorReason: "시스템 단축키 설정(CFPreferences) 저장 및 동기화에 실패했습니다."
                )
            }

            runActivateSettings()
            return ApplyOutcome(
                backups: sortedManagedBackups(),
                succeeded: true,
                errorReason: nil
            )
        }
    }

    /// Restores currently managed backups (merged with any persisted backups) and retains any that fail to synchronize.
    @discardableResult
    func restoreManagedBackups(
        mergingPersisted: [SymbolicHotKeyBackup] = [],
        forShutdown: Bool = false
    ) -> [SymbolicHotKeyBackup] {
        mergePersistedBackups(mergingPersisted)
        let backups = sortedManagedBackups()
        guard !backups.isEmpty else { return [] }
        let remaining = restoreBackupsInternal(
            backups,
            shouldActivate: true,
            forShutdown: forShutdown
        )
        managedBackups = Dictionary(
            remaining.map { ($0.slot, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        return sortedManagedBackups()
    }

    /// Restores arbitrary backups (e.g. from crash recovery), retaining any unconfirmed backups in bridge memory.
    @discardableResult
    func restoreBackups(
        _ backups: [SymbolicHotKeyBackup],
        forShutdown: Bool = false
    ) -> [SymbolicHotKeyBackup] {
        restoreManagedBackups(mergingPersisted: backups, forShutdown: forShutdown)
    }

    private func restoreBackupsInternal(
        _ backups: [SymbolicHotKeyBackup],
        shouldActivate: Bool,
        forShutdown: Bool
    ) -> [SymbolicHotKeyBackup] {
        guard !backups.isEmpty else { return [] }
        guard case .success(var root) = readAllSymbolicHotKeysResult() else {
            // H2: Keep backups intact if reading/synchronizing preferences fails.
            return backups
        }

        var mutatedBackups: [SymbolicHotKeyBackup] = []

        for backup in backups {
            let slotKey = String(backup.slot.rawValue)
            switch inspectSlotState(backup.slot, in: root) {
            case .unparseable:
                // M7: Respect unparseable custom entries untouched.
                continue
            case .absent:
                continue
            case .parsed(let currentLive, _):
                guard currentLive == backup.written else {
                    // User modified the slot manually since CapSnap wrote it; respect user change.
                    continue
                }

                // M7: Prefer lossless raw plist restoration so extra dictionary fields are preserved.
                if let rawData = backup.originalRawPlist,
                   let rawPlistObject = try? PropertyListSerialization.propertyList(
                       from: rawData,
                       options: [],
                       format: nil
                   ) {
                    root[slotKey] = rawPlistObject
                    mutatedBackups.append(backup)
                } else if let restoredSpec = SymbolicHotKeyPlanner.planRestore(
                    currentLive: currentLive,
                    backup: backup
                ) {
                    root[slotKey] = serializeSlotSpec(restoredSpec)
                    mutatedBackups.append(backup)
                } else if backup.original == nil && backup.originalRawPlist == nil {
                    root.removeValue(forKey: slotKey)
                    mutatedBackups.append(backup)
                }
            }
        }

        if !mutatedBackups.isEmpty {
            CFPreferencesSetAppValue(Self.hotKeysKey, root as CFDictionary, Self.domain)
            // H2: Only retire backups after CFPreferencesAppSynchronize and read-back verification succeed.
            guard synchronizePreferences(),
                  case .success(let verifiedRoot) = readAllSymbolicHotKeysResult() else {
                return mutatedBackups
            }

            var unconfirmed: [SymbolicHotKeyBackup] = []
            for backup in mutatedBackups {
                let slotKey = String(backup.slot.rawValue)
                if backup.original == nil && backup.originalRawPlist == nil {
                    if let remainingSpec = parseSlotSpec(from: verifiedRoot[slotKey]),
                       remainingSpec == backup.written {
                        unconfirmed.append(backup)
                    }
                } else if let expectedOriginal = backup.original {
                    if parseSlotSpec(from: verifiedRoot[slotKey]) != expectedOriginal {
                        unconfirmed.append(backup)
                    }
                } else if verifiedRoot[slotKey] == nil {
                    unconfirmed.append(backup)
                }
            }

            if shouldActivate {
                runActivateSettings(forShutdown: forShutdown)
            }
            return unconfirmed
        }

        return []
    }

    // MARK: - Queries for Resolver & Diagnostics

    func occupiedFunctionKeyCodes() -> Set<UInt16> {
        let candidateCodes = Set(TargetFunctionKey.allCases.map(\.virtualKeyCode))
        let root = readAllSymbolicHotKeysDictionary()
        var occupied = Set<UInt16>()

        for (slotKey, rawEntry) in root {
            guard let spec = parseSlotSpec(from: rawEntry), spec.enabled else { continue }
            if let slotInt = Int(slotKey),
               let knownSlot = SymbolicHotKeySlot(rawValue: slotInt),
               let managed = managedBackups[knownSlot],
               managed.written == spec {
                continue
            }
            if spec.keyCode >= 0, spec.keyCode <= Int(UInt16.max) {
                let code = UInt16(spec.keyCode)
                if candidateCodes.contains(code) {
                    occupied.insert(code)
                }
            }
        }

        return occupied
    }

    func isSlot61OccupiedByOther() -> Bool {
        isSlotOccupiedByOther(.selectNext)
    }

    func isSlot60OccupiedByOther() -> Bool {
        isSlotOccupiedByOther(.selectPrevious)
    }

    func isSlotOccupiedByOther(_ slot: SymbolicHotKeySlot) -> Bool {
        guard case .success(let root) = readAllSymbolicHotKeysResult() else {
            return true
        }
        switch inspectSlotState(slot, in: root) {
        case .absent:
            return false
        case .unparseable:
            // M7 & H4: Treat an unparseable non-nil entry as occupied so it is never overwritten.
            return true
        case .parsed(let spec, _):
            let isManaged = managedBackups[slot].map { $0.written == spec } ?? false
            return SymbolicHotKeyPlanner.isOccupiedByOther(
                slot: slot,
                spec: spec,
                isManagedByCapSnap: isManaged
            )
        }
    }

    func isSlotUnparseable(_ slot: SymbolicHotKeySlot) -> Bool {
        let root = readAllSymbolicHotKeysDictionary()
        if case .unparseable = inspectSlotState(slot, in: root) {
            return true
        }
        return false
    }

    func verifyActivePlanLive() -> Bool {
        guard !managedBackups.isEmpty else { return true }
        for (slot, backup) in managedBackups {
            if !verifyLiveHotKeyMatches(slot: slot, expected: backup.written) {
                return false
            }
        }
        return true
    }

    func verifyLiveHotKeyMatches(slot: SymbolicHotKeySlot, expected: SymbolicHotKeySpec) -> Bool {
        let persisted = readSlotSpec(slot)

        // While async activateSettings is applying persisted values to WindowServer, check persisted spec.
        if isActivationInFlight {
            return persisted == expected
        }

        if let getValueFn = Self.cgsGetValueFn {
            var keyEquivBuf: UInt64 = 0
            var keyCodeBuf: UInt64 = 0
            var modifiersBuf: UInt64 = 0

            let err = withUnsafeMutablePointer(to: &keyEquivBuf) { p1 in
                withUnsafeMutablePointer(to: &keyCodeBuf) { p2 in
                    withUnsafeMutablePointer(to: &modifiersBuf) { p3 in
                        getValueFn(Int32(slot.rawValue), p1, p2, p3)
                    }
                }
            }

            if err == 0 {
                let liveKeyCode = Int(UInt16(truncatingIfNeeded: keyCodeBuf))
                let liveModifiers = Int(UInt32(truncatingIfNeeded: modifiersBuf))
                let liveEnabled = Self.cgsIsEnabledFn?(Int32(slot.rawValue)) ?? (persisted?.enabled ?? false)

                let standardModifierMask = 0x001E_0000 // Shift, Control, Option, Command
                let modifiersMatch = (liveModifiers & standardModifierMask) == (expected.modifiers & standardModifierMask)
                return liveEnabled == expected.enabled
                    && liveKeyCode == expected.keyCode
                    && modifiersMatch
            }
        }

        return persisted == expected
    }

    // MARK: - Native Caps Lock Input Switch (TISRomanSwitchState)

    func isNativeCapsLockSwitchEnabled() -> Bool {
        // M6: Always use explicit user/host CFPreferences APIs with kCFPreferencesAnyApplication.
        _ = CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        guard let raw = CFPreferencesCopyValue(
            Self.tisRomanSwitchKey,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ),
        let num = raw as? NSNumber else {
            return false
        }
        return num.intValue == 1
    }

    @discardableResult
    func disableNativeCapsLockSwitch() -> Bool {
        CFPreferencesSetValue(
            Self.tisRomanSwitchKey,
            0 as CFNumber,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        let synced = CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        if synced {
            runActivateSettings()
        }
        return synced
    }

    // MARK: - System Settings Deep Links

    func openKeyboardShortcutsSettings() {
        openSystemSettings(candidates: [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts",
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard",
        ])
    }

    func openInputSourcesSettings() {
        openSystemSettings(candidates: [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?InputSources",
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard",
        ])
    }

    func openModifierKeysSettings() {
        openSystemSettings(candidates: [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?ModifierKeys",
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard",
        ])
    }

    private func openSystemSettings(candidates: [String]) {
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
        let fallbackApp = URL(fileURLWithPath: "/System/Applications/System Settings.app")
        _ = NSWorkspace.shared.open(fallbackApp)
    }

    // MARK: - CFPreferences & Non-Blocking activateSettings Helpers

    func readSlotSpec(_ slot: SymbolicHotKeySlot) -> SymbolicHotKeySpec? {
        let root = readAllSymbolicHotKeysDictionary()
        return parseSlotSpec(from: root[String(slot.rawValue)])
    }

    private func readAllSymbolicHotKeysResult() -> PreferencesReadResult {
        guard CFPreferencesAppSynchronize(Self.domain) else {
            return .syncFailed
        }
        guard let raw = CFPreferencesCopyAppValue(Self.hotKeysKey, Self.domain) else {
            return .success([:])
        }
        guard let dict = raw as? [String: Any] else {
            return .syncFailed
        }
        return .success(dict)
    }

    private func readAllSymbolicHotKeysDictionary() -> [String: Any] {
        if case .success(let dict) = readAllSymbolicHotKeysResult() {
            return dict
        }
        return [:]
    }

    private func synchronizePreferences() -> Bool {
        CFPreferencesAppSynchronize(Self.domain)
    }

    private func inspectSlotState(
        _ slot: SymbolicHotKeySlot,
        in root: [String: Any]
    ) -> SlotEntryState {
        guard let existingRawEntry = root[String(slot.rawValue)] else {
            return .absent
        }
        let rawPlist = try? PropertyListSerialization.data(
            fromPropertyList: existingRawEntry,
            format: .binary,
            options: 0
        )
        if let spec = parseSlotSpec(from: existingRawEntry) {
            return .parsed(spec: spec, rawPlist: rawPlist)
        }
        return .unparseable(rawPlist: rawPlist)
    }

    private func parseSlotSpec(from rawValue: Any?) -> SymbolicHotKeySpec? {
        guard let entry = rawValue as? [String: Any] else { return nil }
        guard let rawEnabled = entry["enabled"] else { return nil }
        let enabled: Bool
        if let num = rawEnabled as? NSNumber {
            enabled = num.boolValue
        } else if let flag = rawEnabled as? Bool {
            enabled = flag
        } else {
            return nil
        }

        guard let valueDict = entry["value"] as? [String: Any],
              let params = valueDict["parameters"] as? [NSNumber],
              params.count >= 3 else {
            return nil
        }
        if let typeStr = valueDict["type"] as? String, typeStr != "standard" {
            return nil
        }
        return SymbolicHotKeySpec(
            enabled: enabled,
            charCode: params[0].intValue,
            keyCode: params[1].intValue,
            modifiers: params[2].intValue
        )
    }

    private func serializeSlotSpec(_ spec: SymbolicHotKeySpec) -> [String: Any] {
        [
            "enabled": spec.enabled,
            "value": [
                "type": "standard",
                "parameters": [spec.charCode, spec.keyCode, spec.modifiers],
            ] as [String: Any],
        ]
    }

    /// M3: Launches `activateSettings` off the main actor with a 1.5s timeout so the main queue never blocks.
    func runActivateSettings(forShutdown: Bool = false) {
        let path = Self.activateSettingsPath
        guard FileManager.default.isExecutableFile(atPath: path) else { return }

        if forShutdown {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["-u", "-virtualSession"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                Task.detached(priority: .utility) {
                    try? await Task.sleep(for: .milliseconds(1500))
                    if process.isRunning {
                        process.terminate()
                    }
                }
            } catch {
                // Non-fatal in restricted environments.
            }
            return
        }

        isActivationInFlight = true
        Task { [weak self] in
            await Self.activateRunner.schedule(executablePath: path) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isActivationInFlight = false
                    self.onActivationCompleted?()
                }
            }
        }
    }
}
