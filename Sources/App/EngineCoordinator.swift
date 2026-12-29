import AppKit
import Core
import CoreGraphics
import Darwin
import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class EngineCoordinator {
    static let shared = EngineCoordinator()

    let preferences: PreferencesStore
    @ObservationIgnored let hidBridge = HIDServiceBridge()
    @ObservationIgnored let symbolicHotKeyBridge = SymbolicHotKeyBridge()
    @ObservationIgnored let carbonHotKeyBridge = CarbonHotKeyBridge()
    @ObservationIgnored let inputSourceObserver = InputSourceObserver()
    @ObservationIgnored let watchdog = SelfHealingWatchdog()
    @ObservationIgnored let hudController = HUDPanelController()
    @ObservationIgnored let feedbackController = FeedbackController()
    @ObservationIgnored private var fullscreenCache: [CGDirectDisplayID: (frame: CGRect, isFullscreen: Bool)] = [:]
    @ObservationIgnored private var fullscreenGeneration: UInt64 = 0
    @ObservationIgnored private let fullscreenDetector = FullscreenDetector()
    @ObservationIgnored private var activeHUDScreenFrame: CGRect?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []

    private struct PendingSuppressedHUD {
        let state: HUDVisualState
        let fallbackLanguageState: HUDVisualState?
        let screenFrame: CGRect
        let capturedAtMs: UInt64
    }

    @ObservationIgnored private var pendingSuppressedHUD: PendingSuppressedHUD?
    private static let pendingHUDMaxAgeMs: UInt64 = 1_000
    private static let languageHUDSuppressionWindowMs: UInt64 = 260

    @ObservationIgnored private var stateMachine: CapsLockStateMachine
    @ObservationIgnored private var holdTimerTask: Task<Void, Never>?
    @ObservationIgnored private var restoreTimerTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var lastCapsHUDUptimeMs: UInt64 = 0
    @ObservationIgnored private var lastObservedSourceID: String?
    @ObservationIgnored private var lastPresentedLanguageSourceID: String?
    @ObservationIgnored private var pendingPairedLanguageSwitchAtMs: UInt64?
    @ObservationIgnored private var pairedLanguageSwitchExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var appNapActivity: NSObjectProtocol?
    @ObservationIgnored private var hasShutDown: Bool = false

    private(set) var isRunning: Bool = false
    private(set) var isPaused: Bool = false
    private(set) var currentResolution: SwitchResolution?
    private(set) var activeTargetKey: TargetFunctionKey = .f19
    private(set) var activePulseKey: TargetFunctionKey?
    private(set) var activeSymbolicSlot: SymbolicHotKeySlot = .selectNext

    private(set) var currentSourceID: String = "com.apple.keylayout.ABC"
    private(set) var currentSourceName: String = "ABC"
    private(set) var currentBadgeText: String = "EN"
    private(set) var isCurrentSourceLatin: Bool = true
    private(set) var enabledInputSourceCount: Int = 2

    private(set) var isCapsLockEngaged: Bool = false
    private(set) var hasPostEventPermission: Bool = false
    private(set) var isNativeCapsSwitchEnabled: Bool = false
    private(set) var hasStaleByHostCapsLockResidue: Bool = false
    private(set) var conflicts: [ConflictItem] = []

    private(set) var detectedKeyboardCount: Int = 0
    private(set) var mappedKeyboardCount: Int = 0
    private(set) var failedKeyboardCount: Int = 0
    private(set) var engineApplyError: String?
    private(set) var lastHardwareError: String?
    private(set) var lastInputSourceError: String?

    private(set) var isLaunchAtLoginEnabled: Bool = false
    private(set) var launchAtLoginRequiresApproval: Bool = false
    private(set) var launchAtLoginError: String?

    init(preferences: PreferencesStore = .shared) {
        self.preferences = preferences
        self.stateMachine = CapsLockStateMachine(config: preferences.makeStateConfig())
        self.hudController.feedbackController = feedbackController
    }

    // MARK: - Computed Display Helpers

    var hasBlockerConflict: Bool {
        conflicts.contains { $0.severity == .blocker }
    }

    var hasWarningConflict: Bool {
        conflicts.contains { $0.severity == .warning }
    }

    var isResolutionUnavailable: Bool {
        guard let resolution = currentResolution else { return false }
        if case .unavailable = resolution.tier {
            return true
        }
        return false
    }

    var isTier0Active: Bool {
        guard let resolution = currentResolution else { return false }
        if case .tier0KernelDirect = resolution.tier {
            return true
        }
        return false
    }

    var isTier1Active: Bool {
        guard let resolution = currentResolution else { return false }
        if case .tier1PulseBridge = resolution.tier {
            return true
        }
        return false
    }

    var isUnlockOnSoloPressSupported: Bool {
        guard let resolution = currentResolution else { return false }
        return preferences.makeStateConfig().isUnlockOnSoloPressSupported(in: resolution.tier)
    }

    var hasEngineFailure: Bool {
        guard !isPaused else { return false }
        return isResolutionUnavailable
            || engineApplyError != nil
            || (isRunning && detectedKeyboardCount > 0 && mappedKeyboardCount == 0 && !stateMachine.isScreenLocked)
    }

    var hasKeyboardWarning: Bool {
        guard !isPaused, isRunning, !stateMachine.isScreenLocked else { return false }
        return mappedKeyboardCount == 0
            || failedKeyboardCount > 0
            || lastHardwareError != nil
            || lastInputSourceError != nil
    }

    var statusAlertMessage: String? {
        guard !isPaused, !stateMachine.isScreenLocked else { return nil }
        if let engineApplyError {
            return engineApplyError
        }
        if isRunning && mappedKeyboardCount == 0 {
            if detectedKeyboardCount == 0 {
                return "연결된 로컬 물리 키보드가 감지되지 않았습니다 (매핑 0대)."
            }
            return "감지된 로컬 키보드(\(detectedKeyboardCount)대) 중 매핑이 활성화된 장치가 없습니다."
        }
        if failedKeyboardCount > 0 {
            return "일부 키보드(\(failedKeyboardCount)대)에 HID 매핑 적용이 실패했습니다."
        }
        let operationWarnings = [lastHardwareError, lastInputSourceError].compactMap { $0 }
        if !operationWarnings.isEmpty {
            return operationWarnings.joined(separator: " · ")
        }
        return nil
    }

    var tierSummaryTitle: String {
        if isPaused {
            return "일시 중지됨"
        }
        if isResolutionUnavailable || engineApplyError != nil {
            return "적용 보류 · 충돌/오류"
        }
        if isTier1Active {
            return "Tier 1 · 확장 펄스 브리지"
        }
        if isTier0Active {
            return "Tier 0 · 무권한 0ms"
        }
        return "대기 중"
    }

    var mappingSummaryText: String {
        if isPaused {
            return "매핑 해제됨"
        }
        if isResolutionUnavailable || engineApplyError != nil {
            return "매핑 미적용"
        }
        if isRunning && mappedKeyboardCount == 0 && !stateMachine.isScreenLocked {
            return "매핑 활성 키보드 0대"
        }
        if let pulse = activePulseKey {
            return "Caps Lock → \(activeTargetKey.displayName) (펄스 \(pulse.displayName))"
        }
        return "Caps Lock → \(activeTargetKey.displayName)"
    }

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        hasShutDown = false

        let bootUUID = preferences.currentBootSessionUUID()

        // H2: Recover leftover mappings/backups from an ungraceful exit and retain unconfirmed ones in bridge + store.
        let leftoverUndos = preferences.loadUndoRecords()
        if !leftoverUndos.isEmpty {
            let remainingUndos = hidBridge.restoreManagedMappings(
                currentBootSessionUUID: bootUUID,
                mergingPersisted: leftoverUndos,
                preserveAuthorizedReplacedForResume: false
            )
            preferences.saveUndoRecords(remainingUndos)
        }

        let leftoverBackups = preferences.loadSymbolicHotKeyBackups()
        if !leftoverBackups.isEmpty {
            let remainingBackups = symbolicHotKeyBridge.restoreManagedBackups(
                mergingPersisted: leftoverBackups,
                forShutdown: false
            )
            preferences.saveSymbolicHotKeyBackups(remainingBackups)
        }

        stateMachine = CapsLockStateMachine(config: preferences.makeStateConfig())
        if SelfHealingWatchdog.queryIsScreenCurrentlyLocked() {
            _ = stateMachine.handle(.screenLocked)
        }

        bindCallbacks()
        installWorkspaceObservers()

        inputSourceObserver.startObserving()
        let (initialSnapshot, initialCount) = inputSourceObserver.refresh()
        applyInputSnapshotToProperties(initialSnapshot, enabledCount: initialCount)
        lastObservedSourceID = initialSnapshot.sourceID

        watchdog.start()
        refreshLaunchAtLoginStatus()

        if appNapActivity == nil {
            appNapActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Maintain responsive Caps Lock switching and HUD timers"
            )
        }

        isRunning = true
        reapplyNow(manualUserOverride: false)
    }

    func reapplyNow(manualUserOverride: Bool = false) {
        let (snapshot, count) = inputSourceObserver.refresh()
        applyInputSnapshotToProperties(snapshot, enabledCount: count)
        hasPostEventPermission = CGPreflightPostEventAccess()
        isNativeCapsSwitchEnabled = symbolicHotKeyBridge.isNativeCapsLockSwitchEnabled()

        // H3: Synchronize live lock state and strictly forbid any mapping/Caps write while screen is locked.
        if SelfHealingWatchdog.queryIsScreenCurrentlyLocked() {
            if !stateMachine.isScreenLocked {
                handleScreenLocked()
            }
            refreshConflicts()
            return
        }
        if stateMachine.isScreenLocked {
            handleScreenUnlocked()
            if !manualUserOverride || isPaused || stateMachine.isScreenLocked {
                return
            }
        }
        if isPaused {
            refreshConflicts()
            return
        }

        let bootUUID = preferences.currentBootSessionUUID()
        hidBridge.mergePersistedUndoRecords(
            preferences.loadUndoRecords(),
            currentBootSessionUUID: bootUUID
        )
        symbolicHotKeyBridge.mergePersistedBackups(preferences.loadSymbolicHotKeyBackups())

        let occupiedKeys = symbolicHotKeyBridge.occupiedFunctionKeyCodes()
            .union(hidBridge.occupiedFunctionKeyCodesFromUserKeyMappings(bootSessionUUID: bootUUID))
        let slot61Occupied = symbolicHotKeyBridge.isSlot61OccupiedByOther()
        let slot60Occupied = symbolicHotKeyBridge.isSlot60OccupiedByOther()

        let resolution = SwitchModeResolver.resolve(
            enabledInputSourceCount: count,
            capsBehavior: preferences.capsBehavior,
            occupiedHotKeyKeyCodes: occupiedKeys,
            slot61OccupiedByOther: slot61Occupied,
            slot60OccupiedByOther: slot60Occupied,
            hasPostEventPermission: hasPostEventPermission
        )
        currentResolution = resolution

        switch resolution.tier {
        case .unavailable(let reason):
            // H4: Never clobber occupied slots/keys; restore any active CapSnap mutations and report diagnostic.
            rollbackActiveSystemMutations(
                bootSessionUUID: bootUUID,
                preserveAuthorizedReplaced: true
            )
            engineApplyError = reason
            lastHardwareError = nil
            lastInputSourceError = nil
            refreshConflicts()
            return

        case .tier0KernelDirect(let targetKey, _):
            activeTargetKey = targetKey
            activePulseKey = nil
            activeSymbolicSlot = .selectNext

            let symbolicOutcome = symbolicHotKeyBridge.applyPlannedHotKey(
                slot: .selectNext,
                targetKey: targetKey,
                persistBackups: { [weak self] backups in
                    self?.preferences.saveSymbolicHotKeyBackups(backups)
                }
            )
            guard symbolicOutcome.succeeded else {
                rollbackActiveSystemMutations(
                    bootSessionUUID: bootUUID,
                    preserveAuthorizedReplaced: true
                )
                engineApplyError = symbolicOutcome.errorReason ?? "시스템 입력 소스 단축키 적용에 실패했습니다."
                refreshConflicts()
                return
            }

            let hidOutcome = hidBridge.applyManagedMapping(
                targetKey: targetKey,
                bootSessionUUID: bootUUID,
                manualUserOverride: manualUserOverride,
                persistUndoRecords: { [weak self] undos in
                    self?.preferences.saveUndoRecords(undos)
                }
            )
            detectedKeyboardCount = hidOutcome.detectedKeyboardCount
            mappedKeyboardCount = hidOutcome.appliedCount
            failedKeyboardCount = hidOutcome.failedCount

            if hidOutcome.enumerationFailed {
                carbonHotKeyBridge.unregisterAll()
                let remainingBackups = symbolicHotKeyBridge.restoreManagedBackups(
                    mergingPersisted: preferences.loadSymbolicHotKeyBackups()
                )
                preferences.saveSymbolicHotKeyBackups(remainingBackups)
                engineApplyError = "로컬 HID 키보드 서비스를 조회할 수 없어 매핑 적용을 보류했습니다."
                refreshConflicts()
                return
            }

            // M2: Check Carbon registration result and roll back HID + SymbolicHotKey if it fails.
            if case .failure(let carbonError) = carbonHotKeyBridge.registerTier0(targetKey: targetKey) {
                rollbackActiveSystemMutations(
                    bootSessionUUID: bootUUID,
                    preserveAuthorizedReplaced: true
                )
                engineApplyError = carbonError.localizedDescription
                refreshConflicts()
                return
            }

            if hidOutcome.detectedKeyboardCount > 0
                && hidOutcome.appliedCount == 0
                && hidOutcome.suspendedDevices.isEmpty {
                engineApplyError = "연결된 로컬 키보드(\(hidOutcome.detectedKeyboardCount)대)에 HID 매핑 적용이 실패했습니다."
            } else {
                engineApplyError = nil
            }

        case .tier1PulseBridge(let triggerKey, let pulseKey, _):
            activeTargetKey = triggerKey
            activePulseKey = pulseKey
            activeSymbolicSlot = .selectPrevious

            let symbolicOutcome = symbolicHotKeyBridge.applyPlannedHotKey(
                slot: .selectPrevious,
                targetKey: pulseKey,
                persistBackups: { [weak self] backups in
                    self?.preferences.saveSymbolicHotKeyBackups(backups)
                }
            )
            guard symbolicOutcome.succeeded else {
                rollbackActiveSystemMutations(
                    bootSessionUUID: bootUUID,
                    preserveAuthorizedReplaced: true
                )
                engineApplyError = symbolicOutcome.errorReason ?? "시스템 입력 소스 단축키 적용에 실패했습니다."
                refreshConflicts()
                return
            }

            let hidOutcome = hidBridge.applyManagedMapping(
                targetKey: triggerKey,
                bootSessionUUID: bootUUID,
                manualUserOverride: manualUserOverride,
                persistUndoRecords: { [weak self] undos in
                    self?.preferences.saveUndoRecords(undos)
                }
            )
            detectedKeyboardCount = hidOutcome.detectedKeyboardCount
            mappedKeyboardCount = hidOutcome.appliedCount
            failedKeyboardCount = hidOutcome.failedCount

            if hidOutcome.enumerationFailed {
                carbonHotKeyBridge.unregisterAll()
                let remainingBackups = symbolicHotKeyBridge.restoreManagedBackups(
                    mergingPersisted: preferences.loadSymbolicHotKeyBackups()
                )
                preferences.saveSymbolicHotKeyBackups(remainingBackups)
                engineApplyError = "로컬 HID 키보드 서비스를 조회할 수 없어 매핑 적용을 보류했습니다."
                refreshConflicts()
                return
            }

            // M2: Roll back HID + SymbolicHotKey if either solo or shift Carbon hotkey fails.
            if case .failure(let carbonError) = carbonHotKeyBridge.registerTier1(triggerKey: triggerKey) {
                rollbackActiveSystemMutations(
                    bootSessionUUID: bootUUID,
                    preserveAuthorizedReplaced: true
                )
                engineApplyError = carbonError.localizedDescription
                refreshConflicts()
                return
            }

            if hidOutcome.detectedKeyboardCount > 0
                && hidOutcome.appliedCount == 0
                && hidOutcome.suspendedDevices.isEmpty {
                engineApplyError = "연결된 로컬 키보드(\(hidOutcome.detectedKeyboardCount)대)에 HID 매핑 적용이 실패했습니다."
            } else {
                engineApplyError = nil
            }
        }

        if preferences.autoSanitizeStuckCaps
            && !stateMachine.userEngagedCaps
            && !stateMachine.isScreenLocked
            && mappedKeyboardCount > 0 {
            if hidBridge.readHardwareCapsLockState() {
                if !hidBridge.setHardwareCapsLockState(false) {
                    lastHardwareError = "하드웨어 Caps Lock 상태 해제 요청이 실패했습니다."
                } else {
                    lastHardwareError = nil
                }
            }
        }

        isCapsLockEngaged = stateMachine.userEngagedCaps
        refreshConflicts()
    }

    /// Explicit manual user recovery ("지금 복구"): overrides external mapping suspension and clears stuck Caps Lock.
    func unstickCapsLockNow() {
        cancelTimers()
        let wasLocked = stateMachine.isScreenLocked
        let shouldRemainLocked = SelfHealingWatchdog.queryIsScreenCurrentlyLocked()
            || (wasLocked && !SelfHealingWatchdog.queryIsSessionConfirmedUnlocked())

        if shouldRemainLocked {
            stateMachine = CapsLockStateMachine(config: preferences.makeStateConfig())
            _ = stateMachine.handle(.screenLocked)
            refreshConflicts()
            return
        }

        let wasEngaged = stateMachine.userEngagedCaps || hidBridge.readHardwareCapsLockState()
        stateMachine = CapsLockStateMachine(config: preferences.makeStateConfig())
        isCapsLockEngaged = false
        lastInputSourceError = nil
        if isPaused {
            isPaused = false
        }
        reapplyNow(manualUserOverride: true)

        let hardwareCleared = hidBridge.setHardwareCapsLockState(false)
        if !hardwareCleared && detectedKeyboardCount > 0 {
            lastHardwareError = "하드웨어 Caps Lock 상태 해제 요청이 실패했습니다."
        } else {
            lastHardwareError = nil
        }

        if wasEngaged && hardwareCleared {
            lastCapsHUDUptimeMs = Self.monotonicNowMs()
            let snapshot = inputSourceObserver.queryCurrentSnapshot()
            lastPresentedLanguageSourceID = snapshot.sourceID
            presentConfirmedHUD(
                state: .capsUnlock,
                kind: .capsLockOff,
                fallbackLanguageState: languageVisualState(for: snapshot)
            )
        }
    }

    /// Explicit user action from Conflict Diagnostics to adopt/override foreign UserKeyMapping.
    func reapplyWithManualOverride() {
        if stateMachine.isScreenLocked {
            guard SelfHealingWatchdog.queryIsSessionConfirmedUnlocked() else { return }
            _ = stateMachine.handle(.screenUnlocked(hardwareCapsLockOn: false))
        } else {
            guard !SelfHealingWatchdog.queryIsScreenCurrentlyLocked() else { return }
        }
        if isPaused {
            isPaused = false
        }
        reapplyNow(manualUserOverride: true)
    }

    func refreshConflicts() {
        isNativeCapsSwitchEnabled = symbolicHotKeyBridge.isNativeCapsLockSwitchEnabled()
        var watchedKeys: [TargetFunctionKey] = [activeTargetKey]
        if let pulse = activePulseKey {
            watchedKeys.append(pulse)
        }

        let hwInputs = hidBridge.collectConflictInputs(
            targetKeys: watchedKeys,
            bootSessionUUID: preferences.currentBootSessionUUID()
        )
        hasStaleByHostCapsLockResidue = hwInputs.hasStaleByHostCapsLockResidue
        let liveMatches = (isPaused || isResolutionUnavailable || engineApplyError != nil)
            ? true
            : symbolicHotKeyBridge.verifyActivePlanLive()

        let unavailableDiagnosticReason: String? = isPaused ? nil : engineApplyError

        let snapshot = SystemConflictSnapshot(
            modifierMappedCapsLockDevices: hwInputs.modifierMappedCapsLockDevices,
            karabinerDaemonRunning: hwInputs.karabinerDaemonRunning,
            karabinerVirtualKeyboardPresent: hwInputs.karabinerVirtualKeyboardPresent,
            runningCompetingApps: hwInputs.runningCompetingApps,
            nativeTISRomanSwitchEnabled: isNativeCapsSwitchEnabled,
            foreignCapsLockUserMappings: hwInputs.foreignCapsLockUserMappings,
            liveHotKeyMatchesPlan: liveMatches,
            resolutionUnavailableReason: unavailableDiagnosticReason,
            suspendedExternalMappingDevices: isPaused ? [] : hwInputs.suspendedExternalMappingDevices
        )
        conflicts = ConflictDiagnostic.evaluate(snapshot)
    }

    func pause() {
        guard !isPaused else { return }
        isPaused = true
        cancelTimers()
        fullscreenGeneration &+= 1
        pendingSuppressedHUD = nil
        hudController.cancelPreview()
        hudController.hideImmediately()

        let wasEngaged = stateMachine.userEngagedCaps
        let wasScreenLocked = stateMachine.isScreenLocked

        rollbackActiveSystemMutations(
            bootSessionUUID: preferences.currentBootSessionUUID(),
            preserveAuthorizedReplaced: false
        )
        engineApplyError = nil
        lastHardwareError = nil
        lastInputSourceError = nil

        if wasEngaged && !wasScreenLocked {
            _ = hidBridge.setHardwareCapsLockState(false)
        }
        stateMachine = CapsLockStateMachine(config: preferences.makeStateConfig())
        if wasScreenLocked {
            _ = stateMachine.handle(.screenLocked)
        }
        isCapsLockEngaged = false

        refreshConflicts()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        reapplyNow(manualUserOverride: false)
    }

    func togglePause() {
        if isPaused {
            resume()
        } else {
            pause()
        }
    }

    func shutdown() {
        guard !hasShutDown else { return }
        hasShutDown = true

        cancelTimers()
        watchdog.shutdown()
        inputSourceObserver.shutdown()
        carbonHotKeyBridge.shutdown()

        if stateMachine.userEngagedCaps && !stateMachine.isScreenLocked {
            _ = hidBridge.setHardwareCapsLockState(false)
        }

        let bootUUID = preferences.currentBootSessionUUID()
        let remainingUndos = hidBridge.restoreManagedMappings(
            currentBootSessionUUID: bootUUID,
            mergingPersisted: preferences.loadUndoRecords(),
            preserveAuthorizedReplacedForResume: false
        )
        preferences.saveUndoRecords(remainingUndos)

        let remainingBackups = symbolicHotKeyBridge.restoreManagedBackups(
            mergingPersisted: preferences.loadSymbolicHotKeyBackups(),
            forShutdown: true
        )
        preferences.saveSymbolicHotKeyBackups(remainingBackups)

        removeWorkspaceObservers()
        hudController.teardown()
        if let activity = appNapActivity {
            ProcessInfo.processInfo.endActivity(activity)
            appNapActivity = nil
        }
        isRunning = false
    }

    private func rollbackActiveSystemMutations(
        bootSessionUUID: String,
        preserveAuthorizedReplaced: Bool
    ) {
        carbonHotKeyBridge.unregisterAll()

        let remainingUndos = hidBridge.restoreManagedMappings(
            currentBootSessionUUID: bootSessionUUID,
            mergingPersisted: preferences.loadUndoRecords(),
            preserveAuthorizedReplacedForResume: preserveAuthorizedReplaced
        )
        preferences.saveUndoRecords(remainingUndos)
        mappedKeyboardCount = 0
        failedKeyboardCount = 0

        let remainingBackups = symbolicHotKeyBridge.restoreManagedBackups(
            mergingPersisted: preferences.loadSymbolicHotKeyBackups()
        )
        preferences.saveSymbolicHotKeyBackups(remainingBackups)
    }

    // MARK: - User Remediation & System Settings Actions

    func disableNativeCapsLockSwitchNow() {
        _ = symbolicHotKeyBridge.disableNativeCapsLockSwitch()
        isNativeCapsSwitchEnabled = symbolicHotKeyBridge.isNativeCapsLockSwitchEnabled()
        refreshConflicts()
    }

    @discardableResult
    func fixCapsLockModifierMapping() -> Bool {
        let cleared = hidBridge.clearCapsLockModifierMapping()
        if cleared {
            lastHardwareError = nil
            if isRunning && !isPaused && !stateMachine.isScreenLocked {
                reapplyNow(manualUserOverride: false)
            } else {
                refreshConflicts()
            }
        } else {
            refreshConflicts()
        }
        return cleared
    }

    func requestPostEventPermission() {
        _ = CGRequestPostEventAccess()
        hasPostEventPermission = CGPreflightPostEventAccess()
        reapplyNow(manualUserOverride: false)
    }

    func openAccessibilityPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            _ = NSWorkspace.shared.open(url)
        }
    }

    func openKeyboardShortcutsSettings() {
        symbolicHotKeyBridge.openKeyboardShortcutsSettings()
    }

    func openModifierKeysSettings() {
        symbolicHotKeyBridge.openModifierKeysSettings()
    }

    func openInputSourcesSettings() {
        symbolicHotKeyBridge.openInputSourcesSettings()
    }

    // MARK: - Login Item (SMAppService.mainApp)

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        isLaunchAtLoginEnabled = (status == .enabled)
        launchAtLoginRequiresApproval = (status == .requiresApproval)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLoginStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: - Internal Event Routing

    private func bindCallbacks() {
        preferences.onPreferencesChanged = { [weak self] in
            self?.handlePreferencesChanged()
        }
        preferences.onDisplayPreferencesChanged = { [weak self] in
            self?.handleDisplayPreferencesChanged()
        }

        symbolicHotKeyBridge.onActivationCompleted = { [weak self] in
            guard let self, self.isRunning, !self.isPaused, !self.stateMachine.isScreenLocked else {
                return
            }
            self.refreshConflicts()
        }

        inputSourceObserver.onSelectedSourceChanged = { [weak self] snapshot in
            self?.handleSelectedInputSourceChanged(snapshot)
        }

        inputSourceObserver.onEnabledSourcesChanged = { [weak self] _ in
            guard let self, !self.isPaused, !self.stateMachine.isScreenLocked else { return }
            self.reapplyNow(manualUserOverride: false)
        }

        carbonHotKeyBridge.onTriggerEvent = { [weak self] kind, phase, nowMs in
            self?.handleCarbonTrigger(kind: kind, phase: phase, nowMs: nowMs)
        }

        watchdog.onHealRequested = { [weak self] _ in
            guard let self, !self.isPaused else { return }
            if self.stateMachine.isScreenLocked {
                if SelfHealingWatchdog.queryIsSessionConfirmedUnlocked() {
                    self.handleScreenUnlocked()
                }
                return
            }
            self.reapplyNow(manualUserOverride: false)
        }

        watchdog.onSystemWake = { [weak self] in
            self?.handleSystemWake()
        }

        watchdog.onScreenUnlocked = { [weak self] in
            self?.handleScreenUnlocked()
        }

        watchdog.onScreenLocked = { [weak self] in
            self?.handleScreenLocked()
        }

        watchdog.onApplicationActivated = { [weak self] in
            self?.handleApplicationActivated()
        }
    }

    private func handlePreferencesChanged() {
        cancelTimers()
        let wasEngaged = stateMachine.userEngagedCaps
        let wasScreenLocked = stateMachine.isScreenLocked || SelfHealingWatchdog.queryIsScreenCurrentlyLocked()
        stateMachine = CapsLockStateMachine(config: preferences.makeStateConfig())
        if wasScreenLocked {
            _ = stateMachine.handle(.screenLocked)
        } else if wasEngaged || preferences.capsBehavior == .disabled {
            let ok = hidBridge.setHardwareCapsLockState(false)
            if !ok && detectedKeyboardCount > 0 {
                lastHardwareError = "하드웨어 Caps Lock 상태 해제 요청이 실패했습니다."
            } else if ok {
                lastHardwareError = nil
            }
        }
        isCapsLockEngaged = stateMachine.userEngagedCaps
        reapplyNow(manualUserOverride: false)
    }

    private func handleCarbonTrigger(
        kind: CarbonHotKeyBridge.TriggerKind,
        phase: CarbonHotKeyBridge.TriggerPhase,
        nowMs: UInt64
    ) {
        // H3: Ignore any hotkey callback while paused or screen locked.
        guard !isPaused, !stateMachine.isScreenLocked else { return }

        let event: CapsLockEvent
        switch (kind, phase) {
        case (.solo, .pressed):
            let liveSourceID = inputSourceObserver.queryCurrentSnapshot().sourceID
            event = .soloTriggerPressed(nowMs: nowMs, sourceID: liveSourceID)
        case (.solo, .released):
            event = .soloTriggerReleased(nowMs: nowMs)
        case (.shift, .pressed):
            let liveSourceID = inputSourceObserver.queryCurrentSnapshot().sourceID
            event = .shiftTriggerPressed(nowMs: nowMs, sourceID: liveSourceID)
        case (.shift, .released):
            event = .shiftTriggerReleased(nowMs: nowMs)
        }
        processStateEvent(event)
    }

    private func handleSelectedInputSourceChanged(_ snapshot: InputSourceObserver.Snapshot) {
        let sourceDidChange = (lastObservedSourceID != nil && lastObservedSourceID != snapshot.sourceID)
        lastObservedSourceID = snapshot.sourceID
        applyInputSnapshotToProperties(snapshot, enabledCount: inputSourceObserver.latestEnabledCount)

        // M4: Cancel pending sleeping restore tasks immediately upon returning to a non-Latin source.
        if !snapshot.isLatin {
            cancelRestoreTimers()
        }

        // Recover from a missed/raced unlock notification only when CGSession explicitly confirms unlocked.
        if !isPaused && stateMachine.isScreenLocked && SelfHealingWatchdog.queryIsSessionConfirmedUnlocked() {
            handleScreenUnlocked()
        }

        // H3: Never read/write hardware Caps Lock or show HUD while screen is locked.
        guard !isPaused, !stateMachine.isScreenLocked else {
            _ = stateMachine.handle(.inputSourceChanged(
                isLatin: snapshot.isLatin,
                hardwareCapsLockOn: false,
                sourceID: snapshot.sourceID
            ))
            return
        }

        let hwCapsOn = preferences.autoSanitizeStuckCaps
            ? hidBridge.readHardwareCapsLockState()
            : stateMachine.userEngagedCaps
        processStateEvent(.inputSourceChanged(
            isLatin: snapshot.isLatin,
            hardwareCapsLockOn: hwCapsOn,
            sourceID: snapshot.sourceID
        ))

        if sourceDidChange {
            let nowMs = Self.monotonicNowMs()
            let decision = HUDLanguageSuppressionPolicy.decideLanguageHUD(
                nowMs: nowMs,
                lastCapsHUDMs: lastCapsHUDUptimeMs,
                lastPresentedID: lastPresentedLanguageSourceID,
                newID: snapshot.sourceID,
                pendingPairedSwitchAtMs: pendingPairedLanguageSwitchAtMs,
                windowMs: Self.languageHUDSuppressionWindowMs
            )
            if decision.consumesPairedLanguageSwitch {
                clearPendingPairedLanguageSwitch()
            }
            if decision.shouldPresent {
                lastPresentedLanguageSourceID = snapshot.sourceID
                presentConfirmedHUD(
                    state: languageVisualState(for: snapshot),
                    kind: .language
                )
            } else if decision.consumesPairedLanguageSwitch {
                lastPresentedLanguageSourceID = snapshot.sourceID
            }
        }
    }

    private func handleSystemWake() {
        guard !isPaused else { return }

        // H3: If CGSession reports locked or unconfirmed, ensure locked state and do nothing else.
        if SelfHealingWatchdog.queryIsScreenCurrentlyLocked() {
            if !stateMachine.isScreenLocked {
                handleScreenLocked()
            }
            return
        }

        // CGSession explicitly confirmed unlocked; recover if a prior unlock notification was missed or raced.
        if stateMachine.isScreenLocked {
            handleScreenUnlocked()
            watchdog.scheduleTwoStageHeal()
            return
        }

        let hwCapsOn = preferences.autoSanitizeStuckCaps
            ? hidBridge.readHardwareCapsLockState()
            : stateMachine.userEngagedCaps
        processStateEvent(.systemWake(hardwareCapsLockOn: hwCapsOn))
        watchdog.scheduleTwoStageHeal()
    }

    private func handleScreenUnlocked() {
        guard SelfHealingWatchdog.queryIsSessionConfirmedUnlocked() else { return }
        if isPaused {
            _ = stateMachine.handle(.screenUnlocked(hardwareCapsLockOn: false))
            return
        }
        let hwCapsOn = preferences.autoSanitizeStuckCaps
            ? hidBridge.readHardwareCapsLockState()
            : stateMachine.userEngagedCaps
        processStateEvent(.screenUnlocked(hardwareCapsLockOn: hwCapsOn))
    }

    private func handleScreenLocked() {
        watchdog.cancelScheduledHeal()
        fullscreenGeneration &+= 1
        pendingSuppressedHUD = nil
        clearPendingPairedLanguageSwitch()
        hudController.cancelPreview()
        hudController.hideImmediately()
        if isPaused {
            _ = stateMachine.handle(.screenLocked)
            return
        }
        processStateEvent(.screenLocked)
    }

    private func handleApplicationActivated() {
        // H3: Strictly ignore application activation while screen is locked or unconfirmed.
        if SelfHealingWatchdog.queryIsScreenCurrentlyLocked() {
            if !stateMachine.isScreenLocked {
                handleScreenLocked()
            }
            return
        }

        // CGSession explicitly confirmed unlocked; recover if a prior unlock notification was missed or raced.
        if stateMachine.isScreenLocked {
            handleScreenUnlocked()
        }

        fullscreenCache.removeAll()
        fullscreenDetector.invalidate()
        fullscreenGeneration &+= 1

        let (snapshot, count) = inputSourceObserver.refresh()
        lastObservedSourceID = snapshot.sourceID
        applyInputSnapshotToProperties(snapshot, enabledCount: count)

        let updatedPerm = CGPreflightPostEventAccess()
        if updatedPerm != hasPostEventPermission {
            hasPostEventPermission = updatedPerm
            reapplyNow(manualUserOverride: false)
            return
        }

        if !isPaused,
           preferences.autoSanitizeStuckCaps,
           !stateMachine.userEngagedCaps,
           mappedKeyboardCount > 0 {
            if hidBridge.readHardwareCapsLockState() {
                if !hidBridge.setHardwareCapsLockState(false) {
                    lastHardwareError = "하드웨어 Caps Lock 상태 해제 요청이 실패했습니다."
                } else {
                    lastHardwareError = nil
                }
            }
        }

        refreshLaunchAtLoginStatus()
        if !conflicts.isEmpty || hasEngineFailure || hasKeyboardWarning {
            refreshConflicts()
        }
        reevaluateHUDVisibility(cancelPreview: false)
    }

    private func applyInputSnapshotToProperties(
        _ snapshot: InputSourceObserver.Snapshot,
        enabledCount: Int
    ) {
        currentSourceID = snapshot.sourceID
        currentSourceName = snapshot.localizedName
        currentBadgeText = snapshot.shortBadge
        isCurrentSourceLatin = snapshot.isLatin
        enabledInputSourceCount = enabledCount
    }

    // MARK: - State Machine Action Execution

    private func processStateEvent(_ event: CapsLockEvent) {
        let previousEngaged = stateMachine.userEngagedCaps
        let actions = stateMachine.handle(event)
        let currentEngaged = stateMachine.userEngagedCaps
        isCapsLockEngaged = currentEngaged

        let engagedChanged = (previousEngaged != currentEngaged)
        let hasCapsUnlockAction = actions.contains(.setHardwareCapsLock(false))
        let hasLanguageSwitchAction = actions.contains(.triggerLanguageSwitch)
        let isPairedCapsUnlockSwitch = hasCapsUnlockAction && hasLanguageSwitchAction
        var restoreTargetSourceID: String?
        for action in actions {
            if case .restoreInputSource(let sourceID) = action {
                restoreTargetSourceID = sourceID
                break
            }
        }

        // Paired Caps unlock + language switch: perform the switch first so the capsUnlock HUD
        // and suppression bookkeeping use the newly selected language.
        let pairedLanguageSnapshot = isPairedCapsUnlockSwitch
            ? performPairedLanguageSwitch()
            : nil

        for action in actions {
            if isPairedCapsUnlockSwitch, case .triggerLanguageSwitch = action {
                continue
            }
            executeAction(
                action,
                engagedChanged: engagedChanged,
                restoreTargetSourceID: restoreTargetSourceID,
                pairedLanguageSnapshot: pairedLanguageSnapshot
            )
        }
    }

    private func executeAction(
        _ action: CapsLockAction,
        engagedChanged: Bool,
        restoreTargetSourceID: String?,
        pairedLanguageSnapshot: InputSourceObserver.Snapshot? = nil
    ) {
        switch action {
        case .triggerLanguageSwitch:
            guard !stateMachine.isScreenLocked else { return }
            performLanguageSwitch()

        case .restoreInputSource(let sourceID):
            guard !stateMachine.isScreenLocked else { return }
            // Pre-record the restore target so its imminent source-change notification is treated
            // as part of the Caps Lock HUD burst instead of overwriting it.
            lastPresentedLanguageSourceID = sourceID
            // H5 & M8: Restore the exact saved input source directly and keep input-source errors separate from hardware errors.
            if !inputSourceObserver.selectInputSource(id: sourceID) {
                lastInputSourceError = "원본 입력 소스(\(sourceID)) 복원에 실패해 대체 전환을 수행했습니다."
                performLanguageSwitch(preserveExistingInputError: true)
            } else {
                lastInputSourceError = nil
            }

        case .setHardwareCapsLock(let enabled):
            guard !stateMachine.isScreenLocked else { return }
            let ok = hidBridge.setHardwareCapsLockState(enabled)
            if !ok && detectedKeyboardCount > 0 {
                lastHardwareError = "하드웨어 Caps Lock 상태 변경 요청이 실패했습니다."
            } else {
                lastHardwareError = nil
            }
            isCapsLockEngaged = stateMachine.userEngagedCaps
            if ok, engagedChanged {
                let nowMs = Self.monotonicNowMs()
                if !enabled, pairedLanguageSnapshot != nil {
                    markPendingPairedLanguageSwitch(nowMs: nowMs)
                }
                lastCapsHUDUptimeMs = nowMs
                let fallbackLanguageState: HUDVisualState?
                if enabled {
                    fallbackLanguageState = nil
                } else if let pairedLanguageSnapshot {
                    lastPresentedLanguageSourceID = pairedLanguageSnapshot.sourceID
                    fallbackLanguageState = languageVisualState(for: pairedLanguageSnapshot)
                } else if let restoreTargetSourceID {
                    lastPresentedLanguageSourceID = restoreTargetSourceID
                    fallbackLanguageState = languageVisualState(forSourceID: restoreTargetSourceID)
                } else {
                    let snapshot = inputSourceObserver.queryCurrentSnapshot()
                    lastPresentedLanguageSourceID = snapshot.sourceID
                    fallbackLanguageState = languageVisualState(for: snapshot)
                }
                presentConfirmedHUD(
                    state: enabled ? .capsLock : .capsUnlock,
                    kind: enabled ? .capsLockOn : .capsLockOff,
                    fallbackLanguageState: fallbackLanguageState
                )
            }

        case .scheduleHoldTimer(let generation, let delayMs):
            holdTimerTask?.cancel()
            holdTimerTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(Int64(delayMs)))
                guard !Task.isCancelled, let self else { return }
                self.processStateEvent(.holdTimerFired(generation: generation))
            }

        case .cancelHoldTimer:
            holdTimerTask?.cancel()
            holdTimerTask = nil

        case .scheduleCapsRestore(let generation, let delaysMs):
            cancelRestoreTimers()
            for delayMs in delaysMs {
                let task = Task { @MainActor [weak self] in
                    if delayMs > 0 {
                        try? await Task.sleep(for: .milliseconds(Int64(delayMs)))
                    }
                    guard !Task.isCancelled, let self else { return }
                    self.processStateEvent(.restoreTimerFired(generation: generation))
                }
                restoreTimerTasks.append(task)
            }

        case .temporarilySuspendMapping:
            cancelTimers()
            watchdog.cancelScheduledHeal()
            carbonHotKeyBridge.unregisterAll()
            let remainingUndos = hidBridge.restoreManagedMappings(
                currentBootSessionUUID: preferences.currentBootSessionUUID(),
                mergingPersisted: preferences.loadUndoRecords(),
                preserveAuthorizedReplacedForResume: true
            )
            preferences.saveUndoRecords(remainingUndos)
            mappedKeyboardCount = 0

        case .reapplyMapping:
            guard !stateMachine.isScreenLocked else { return }
            reapplyNow(manualUserOverride: false)
        }
    }

    private func performPairedLanguageSwitch() -> InputSourceObserver.Snapshot {
        let before = inputSourceObserver.queryCurrentSnapshot()
        let enabled = inputSourceObserver.enabledInputSourceSnapshots()
        let targetID: String? = enabled.count >= 2
            ? inputSourceObserver.selectionTracker.preferredToggleTargetID(
                current: before.descriptor,
                enabled: enabled.map(\.descriptor)
            )
            : nil
        guard performLanguageSwitch() else {
            return inputSourceObserver.queryCurrentSnapshot()
        }
        let current = inputSourceObserver.queryCurrentSnapshot()
        if current.sourceID != before.sourceID {
            return current
        }
        if let targetID, let target = enabled.first(where: { $0.sourceID == targetID }) {
            return target
        }
        return current
    }

    @discardableResult
    private func performLanguageSwitch(preserveExistingInputError: Bool = false) -> Bool {
        // H5: When 3+ input sources are enabled in Tier 1, toggle deterministically between the tracked
        // Korean/Latin (or MRU 2) sources so rapid switching never cycles into a 3rd language via slot 60.
        if isTier1Active && enabledInputSourceCount >= 3 {
            if inputSourceObserver.selectPreferredToggleInputSource() {
                if !preserveExistingInputError {
                    lastInputSourceError = nil
                }
                return true
            }
        }

        let pulseKeyCode = (activePulseKey ?? activeTargetKey).virtualKeyCode
        var usedFallback = false
        var fallbackSucceeded = false
        carbonHotKeyBridge.sendSwitchPulse(keyCode: pulseKeyCode) { [weak self] in
            usedFallback = true
            guard let self else { return }
            if !self.inputSourceObserver.selectPreferredToggleInputSource() {
                self.lastInputSourceError = "입력 소스 전환(TISSelectInputSource) 호출이 실패했습니다."
            } else {
                fallbackSucceeded = true
                if !preserveExistingInputError {
                    self.lastInputSourceError = nil
                }
            }
        }
        if usedFallback {
            return fallbackSucceeded
        }
        if !preserveExistingInputError {
            lastInputSourceError = nil
        }
        return true
    }

    private func cancelTimers() {
        holdTimerTask?.cancel()
        holdTimerTask = nil
        cancelRestoreTimers()
        clearPendingPairedLanguageSwitch()
    }

    private func markPendingPairedLanguageSwitch(nowMs: UInt64) {
        pairedLanguageSwitchExpiryTask?.cancel()
        pendingPairedLanguageSwitchAtMs = nowMs
        pairedLanguageSwitchExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int64(Self.languageHUDSuppressionWindowMs) + 1))
            guard !Task.isCancelled, let self else { return }
            if self.pendingPairedLanguageSwitchAtMs == nowMs {
                self.pendingPairedLanguageSwitchAtMs = nil
                self.pairedLanguageSwitchExpiryTask = nil
            }
        }
    }

    private func clearPendingPairedLanguageSwitch() {
        pairedLanguageSwitchExpiryTask?.cancel()
        pairedLanguageSwitchExpiryTask = nil
        pendingPairedLanguageSwitchAtMs = nil
    }

    private func cancelRestoreTimers() {
        for task in restoreTimerTasks {
            task.cancel()
        }
        restoreTimerTasks.removeAll()
    }


    // MARK: - HUD & Feedback Presentation

    func previewHUD(screen: NSScreen? = nil) {
        guard HUDDisplayPolicy.shouldShow(
            hudEnabled: preferences.hudEnabled,
            hideInFullscreen: preferences.hideHUDInFullscreen,
            isFrontmostFullscreen: false,
            isPreview: true
        ) else { return }
        guard !stateMachine.isScreenLocked,
              !SelfHealingWatchdog.queryIsScreenCurrentlyLocked() else { return }
        fullscreenGeneration &+= 1
        let target = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let target else { return }
        hudController.previewCurrentTheme(
            theme: preferences.hudTheme,
            feedbackMode: preferences.feedbackMode,
            screen: target
        )
    }

    func cancelHUDPreview() {
        pendingSuppressedHUD = nil
        hudController.cancelPreview()
    }

    private func handleDisplayPreferencesChanged() {
        hudController.cancelPreview()
        guard preferences.hudEnabled else {
            fullscreenGeneration &+= 1
            pendingSuppressedHUD = nil
            hudController.hideImmediately()
            return
        }
        reevaluateHUDVisibility(cancelPreview: false)
    }

    private func presentConfirmedHUD(
        state: HUDVisualState,
        kind: FeedbackController.Kind,
        fallbackLanguageState: HUDVisualState? = nil
    ) {
        hudController.cancelPreview()
        guard !isPaused,
              !stateMachine.isScreenLocked,
              !SelfHealingWatchdog.queryIsScreenCurrentlyLocked() else {
            return
        }

        feedbackController.play(mode: preferences.feedbackMode, kind: kind)

        guard let screen = targetScreen() else { return }
        let screenFrame = screen.frame
        let cached = cachedFullscreen(for: screen)
        let shouldShow = HUDDisplayPolicy.shouldShow(
            hudEnabled: preferences.hudEnabled,
            hideInFullscreen: preferences.hideHUDInFullscreen,
            isFrontmostFullscreen: cached ?? false,
            isPreview: false
        )
        activeHUDScreenFrame = screenFrame

        if shouldShow {
            pendingSuppressedHUD = nil
            hudController.showReal(
                state: state,
                theme: preferences.hudTheme,
                on: screen,
                fallbackLanguageState: fallbackLanguageState
            )
        } else {
            hudController.hideImmediately()
            if preferences.hudEnabled && preferences.hideHUDInFullscreen && cached == true {
                pendingSuppressedHUD = PendingSuppressedHUD(
                    state: state,
                    fallbackLanguageState: fallbackLanguageState,
                    screenFrame: screenFrame,
                    capturedAtMs: Self.monotonicNowMs()
                )
            } else {
                pendingSuppressedHUD = nil
            }
        }

        if preferences.hudEnabled && preferences.hideHUDInFullscreen {
            evaluateFullscreen(for: screen, hideIfNeeded: true)
        }
    }

    private func languageVisualState(for snapshot: InputSourceObserver.Snapshot) -> HUDVisualState {
        HUDPanelController.Payload.language(badge: snapshot.shortBadge).visualState
    }

    private func languageVisualState(forSourceID sourceID: String) -> HUDVisualState {
        let snapshot = inputSourceObserver.enabledInputSourceSnapshots().first(where: { $0.sourceID == sourceID })
            ?? inputSourceObserver.queryCurrentSnapshot()
        return languageVisualState(for: snapshot)
    }

    private func targetScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func cachedFullscreen(for screen: NSScreen) -> Bool? {
        guard let displayID = FullscreenDetector.displayID(of: screen),
              let entry = fullscreenCache[displayID],
              entry.frame.equalTo(screen.frame) else {
            return nil
        }
        return entry.isFullscreen
    }

    private func evaluateFullscreen(for screen: NSScreen, hideIfNeeded: Bool) {
        guard preferences.hudEnabled && preferences.hideHUDInFullscreen else { return }

        fullscreenGeneration &+= 1
        let generation = fullscreenGeneration
        let screenFrame = screen.frame
        let visibleFrame = screen.visibleFrame
        let displayID = FullscreenDetector.displayID(of: screen)
        let primaryTopY = NSScreen.screens.first?.frame.maxY ?? screenFrame.maxY
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let ownFullscreen = NSApp.windows.contains { window in
            window.isVisible && window.styleMask.contains(.fullScreen)
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let isFullscreen = await self.fullscreenDetector.evaluate(
                screenFrame: screenFrame,
                screenVisibleFrame: visibleFrame,
                primaryTopY: primaryTopY,
                frontmostPID: frontmostPID,
                selfPID: selfPID,
                ownWindowFullscreen: ownFullscreen
            )
            guard self.fullscreenGeneration == generation else { return }
            if let displayID {
                self.fullscreenCache[displayID] = (frame: screenFrame, isFullscreen: isFullscreen)
            }
            guard hideIfNeeded,
                  let activeFrame = self.activeHUDScreenFrame,
                  activeFrame.equalTo(screenFrame) else {
                return
            }
            let isPreview = self.hudController.isPresentingPreview
            let shouldShow = HUDDisplayPolicy.shouldShow(
                hudEnabled: self.preferences.hudEnabled,
                hideInFullscreen: self.preferences.hideHUDInFullscreen,
                isFrontmostFullscreen: isFullscreen,
                isPreview: isPreview
            )
            if isPreview {
                return
            }
            if isFullscreen {
                self.pendingSuppressedHUD = nil
                if !shouldShow {
                    self.hudController.hideImmediately()
                }
                return
            }
            guard shouldShow,
                  !self.isPaused,
                  !self.stateMachine.isScreenLocked,
                  !SelfHealingWatchdog.queryIsScreenCurrentlyLocked() else {
                if !shouldShow {
                    self.hudController.hideImmediately()
                }
                return
            }
            let nowMs = Self.monotonicNowMs()
            if let pending = self.pendingSuppressedHUD {
                let isValid = pending.screenFrame.equalTo(screenFrame)
                    && nowMs >= pending.capturedAtMs
                    && nowMs - pending.capturedAtMs <= Self.pendingHUDMaxAgeMs
                if isValid, let target = NSScreen.screens.first(where: { $0.frame.equalTo(screenFrame) }) {
                    self.pendingSuppressedHUD = nil
                    self.hudController.showReal(
                        state: pending.state,
                        theme: self.preferences.hudTheme,
                        on: target,
                        fallbackLanguageState: pending.fallbackLanguageState
                    )
                } else {
                    self.pendingSuppressedHUD = nil
                }
            }
        }
    }

    private func reevaluateHUDVisibility(cancelPreview: Bool) {
        if cancelPreview {
            hudController.cancelPreview()
        }
        guard preferences.hudEnabled && preferences.hideHUDInFullscreen else { return }
        let screen: NSScreen?
        if let activeFrame = activeHUDScreenFrame {
            screen = NSScreen.screens.first(where: { $0.frame.equalTo(activeFrame) })
        } else {
            screen = targetScreen()
        }
        if let screen {
            evaluateFullscreen(for: screen, hideIfNeeded: true)
        }
    }

    private func installWorkspaceObservers() {
        removeWorkspaceObservers()
        let center = NSWorkspace.shared.notificationCenter
        let spaceObserver = center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fullscreenCache.removeAll()
                self.fullscreenDetector.invalidate()
                self.fullscreenGeneration &+= 1
                self.reevaluateHUDVisibility(cancelPreview: true)
            }
        }
        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fullscreenCache.removeAll()
                self.fullscreenDetector.invalidate()
                self.fullscreenGeneration &+= 1
                self.reevaluateHUDVisibility(cancelPreview: true)
            }
        }
        workspaceObservers = [spaceObserver, screenObserver]
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    private static func monotonicNowMs() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1_000_000
    }
}
