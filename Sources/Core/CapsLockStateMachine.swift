/// Configuration for the deterministic Caps Lock state machine.
public struct CapsLockStateConfig: Equatable, Sendable {
    public var behavior: CapsLockBehavior
    public var holdThresholdMs: UInt64
    public var shiftOverlapGuardMs: UInt64
    public var restoreDelaysMs: [UInt64]
    /// Applies only in `.shiftCapsLock` mode when solo Caps Lock events are observed (Tier 1).
    public var unlockOnSoloPress: Bool

    public init(
        behavior: CapsLockBehavior,
        holdThresholdMs: UInt64 = 400,
        shiftOverlapGuardMs: UInt64 = 120,
        restoreDelaysMs: [UInt64] = [0, 50, 150],
        unlockOnSoloPress: Bool = true
    ) {
        self.behavior = behavior
        self.holdThresholdMs = holdThresholdMs
        self.shiftOverlapGuardMs = shiftOverlapGuardMs
        self.restoreDelaysMs = restoreDelaysMs
        self.unlockOnSoloPress = unlockOnSoloPress
    }

    /// Returns whether solo-press Caps unlock can operate under the given active tier.
    /// In Tier 0, solo Caps Lock bypasses Carbon and triggers the kernel/WindowServer shortcut directly.
    public func isUnlockOnSoloPressSupported(in tier: SwitchTier) -> Bool {
        guard behavior == .shiftCapsLock else { return false }
        if case .tier1PulseBridge = tier {
            return true
        }
        return false
    }
}

/// Input events fed into the state machine.
public enum CapsLockEvent: Equatable, Sendable {
    case shiftTriggerPressed(nowMs: UInt64, sourceID: String? = nil)
    case shiftTriggerReleased(nowMs: UInt64)
    case soloTriggerPressed(nowMs: UInt64, sourceID: String? = nil)
    case soloTriggerReleased(nowMs: UInt64)
    case holdTimerFired(generation: UInt64)
    case restoreTimerFired(generation: UInt64)
    case inputSourceChanged(isLatin: Bool, hardwareCapsLockOn: Bool, sourceID: String? = nil)
    case systemWake(hardwareCapsLockOn: Bool)
    case screenUnlocked(hardwareCapsLockOn: Bool)
    case screenLocked
}

/// Side-effect intents emitted by the state machine.
public enum CapsLockAction: Equatable, Sendable {
    case triggerLanguageSwitch
    case restoreInputSource(sourceID: String)
    case setHardwareCapsLock(Bool)
    case scheduleHoldTimer(generation: UInt64, delayMs: UInt64)
    case cancelHoldTimer
    case scheduleCapsRestore(generation: UInt64, delaysMs: [UInt64])
    case temporarilySuspendMapping
    case reapplyMapping
}

/// Deterministic, OS-free Caps Lock state machine.
public struct CapsLockStateMachine: Sendable {
    public let config: CapsLockStateConfig

    public private(set) var userEngagedCaps: Bool = false
    public private(set) var isScreenLocked: Bool = false
    public private(set) var lastKnownHardwareCapsLockOn: Bool = false
    public var restoreGeneration: UInt64 { restoreGenerationCounter }

    private var shiftPressedAtMs: UInt64?
    private var pendingHoldGeneration: UInt64?
    private var pendingHoldOriginalSourceID: String?
    private var lastKnownSourceID: String?
    private var holdGenerationCounter: UInt64 = 0
    private var restoreGenerationCounter: UInt64 = 0
    private var isRestoreScheduled: Bool = false
    private var lastInputIsLatin: Bool = false

    public init(config: CapsLockStateConfig = CapsLockStateConfig(behavior: .shiftCapsLock)) {
        self.config = config
    }

    public mutating func handle(_ event: CapsLockEvent) -> [CapsLockAction] {
        switch event {
        case .shiftTriggerPressed(let nowMs, let sourceID):
            guard !isScreenLocked else { return [] }
            shiftPressedAtMs = nowMs
            switch config.behavior {
            case .disabled:
                return [.triggerLanguageSwitch]
            case .shiftCapsLock:
                if config.shiftOverlapGuardMs == 0 {
                    return toggleCaps()
                }
                return []
            case .holdToLock:
                return beginHold(sourceID: sourceID)
            }

        case .shiftTriggerReleased(let nowMs):
            guard !isScreenLocked else { return [] }
            let pressedAt = shiftPressedAtMs
            shiftPressedAtMs = nil
            switch config.behavior {
            case .disabled:
                return []
            case .shiftCapsLock:
                guard config.shiftOverlapGuardMs > 0, let pressedAt else {
                    return []
                }
                let duration = nowMs >= pressedAt ? nowMs - pressedAt : 0
                if duration < config.shiftOverlapGuardMs {
                    return [.triggerLanguageSwitch]
                }
                return toggleCaps()
            case .holdToLock:
                return endHold()
            }

        case .soloTriggerPressed(_, let sourceID):
            guard !isScreenLocked else { return [] }
            switch config.behavior {
            case .disabled:
                return [.triggerLanguageSwitch]
            case .shiftCapsLock:
                if userEngagedCaps, config.unlockOnSoloPress {
                    userEngagedCaps = false
                    cancelPendingRestore()
                    return [.setHardwareCapsLock(false), .triggerLanguageSwitch]
                }
                return [.triggerLanguageSwitch]
            case .holdToLock:
                return beginHold(sourceID: sourceID)
            }

        case .soloTriggerReleased:
            guard !isScreenLocked else { return [] }
            switch config.behavior {
            case .disabled, .shiftCapsLock:
                return []
            case .holdToLock:
                return endHold()
            }

        case .holdTimerFired(let generation):
            guard !isScreenLocked,
                  config.behavior == .holdToLock,
                  pendingHoldGeneration == generation else {
                return []
            }
            let savedSourceID = pendingHoldOriginalSourceID
            pendingHoldGeneration = nil
            pendingHoldOriginalSourceID = nil
            userEngagedCaps.toggle()
            if !userEngagedCaps {
                cancelPendingRestore()
            }
            let revertAction: CapsLockAction
            if let savedSourceID {
                revertAction = .restoreInputSource(sourceID: savedSourceID)
            } else {
                revertAction = .triggerLanguageSwitch
            }
            return [.setHardwareCapsLock(userEngagedCaps), revertAction]

        case .restoreTimerFired(let generation):
            guard !isScreenLocked,
                  isRestoreScheduled,
                  generation == restoreGenerationCounter else {
                return []
            }
            return [.setHardwareCapsLock(userEngagedCaps)]

        case .inputSourceChanged(let isLatin, let hardwareCapsLockOn, let sourceID):
            let previousLatin = lastInputIsLatin
            lastInputIsLatin = isLatin
            if let sourceID {
                lastKnownSourceID = sourceID
            }
            // M4: Invalidate any scheduled Caps Lock restore immediately upon returning to a non-Latin source.
            if !isLatin {
                cancelPendingRestore()
            }
            guard !isScreenLocked else {
                return []
            }
            lastKnownHardwareCapsLockOn = hardwareCapsLockOn

            var actions: [CapsLockAction] = []
            if !userEngagedCaps && hardwareCapsLockOn {
                actions.append(.setHardwareCapsLock(false))
                lastKnownHardwareCapsLockOn = false
            }
            if userEngagedCaps && !previousLatin && isLatin {
                restoreGenerationCounter &+= 1
                isRestoreScheduled = true
                actions.append(.scheduleCapsRestore(
                    generation: restoreGenerationCounter,
                    delaysMs: config.restoreDelaysMs
                ))
            }
            return actions

        case .systemWake(let hardwareCapsLockOn):
            // H3: Never clear isScreenLocked or touch mappings/hardware Caps Lock on wake while locked.
            guard !isScreenLocked else {
                return []
            }
            lastKnownHardwareCapsLockOn = hardwareCapsLockOn
            var actions: [CapsLockAction] = []
            if !userEngagedCaps && hardwareCapsLockOn {
                actions.append(.setHardwareCapsLock(false))
                lastKnownHardwareCapsLockOn = false
            }
            actions.append(.reapplyMapping)
            return actions

        case .screenUnlocked(let hardwareCapsLockOn):
            isScreenLocked = false
            lastKnownHardwareCapsLockOn = hardwareCapsLockOn
            var actions: [CapsLockAction] = []
            if !userEngagedCaps && hardwareCapsLockOn {
                actions.append(.setHardwareCapsLock(false))
                lastKnownHardwareCapsLockOn = false
            }
            actions.append(.reapplyMapping)
            return actions

        case .screenLocked:
            isScreenLocked = true
            shiftPressedAtMs = nil
            pendingHoldGeneration = nil
            pendingHoldOriginalSourceID = nil
            cancelPendingRestore()
            return [.temporarilySuspendMapping]
        }
    }

    private mutating func toggleCaps() -> [CapsLockAction] {
        userEngagedCaps.toggle()
        if !userEngagedCaps {
            cancelPendingRestore()
        }
        return [.setHardwareCapsLock(userEngagedCaps)]
    }

    private mutating func beginHold(sourceID: String?) -> [CapsLockAction] {
        holdGenerationCounter &+= 1
        pendingHoldGeneration = holdGenerationCounter
        pendingHoldOriginalSourceID = sourceID ?? lastKnownSourceID
        return [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(
                generation: holdGenerationCounter,
                delayMs: config.holdThresholdMs
            ),
        ]
    }

    private mutating func endHold() -> [CapsLockAction] {
        guard pendingHoldGeneration != nil else {
            return []
        }
        pendingHoldGeneration = nil
        pendingHoldOriginalSourceID = nil
        return [.cancelHoldTimer]
    }

    private mutating func cancelPendingRestore() {
        if isRestoreScheduled {
            restoreGenerationCounter &+= 1
            isRestoreScheduled = false
        }
    }
}
