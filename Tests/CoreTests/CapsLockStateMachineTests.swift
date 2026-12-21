import Testing
import Core

@Suite("CapsLockStateMachine")
struct CapsLockStateMachineTests {
    private func engagedCapsMachine(
        behavior: CapsLockBehavior = .shiftCapsLock
    ) -> CapsLockStateMachine {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: behavior))
        _ = machine.handle(.shiftTriggerPressed(nowMs: 0))
        _ = machine.handle(.shiftTriggerReleased(nowMs: 120))
        return machine
    }

    @Test("Disabled mode switches language on Shift+Caps press and clears stuck hardware Caps Lock")
    func disabledMode() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .disabled))
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 100)) == [.triggerLanguageSwitch])
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 110)) == [])
        #expect(machine.handle(.soloTriggerPressed(nowMs: 200)) == [.triggerLanguageSwitch])
        #expect(machine.handle(.soloTriggerReleased(nowMs: 230)) == [])
        #expect(machine.userEngagedCaps == false)
        #expect(machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: true)) == [
            .setHardwareCapsLock(false),
        ])
        #expect(machine.lastKnownHardwareCapsLockOn == false)
    }

    @Test("Shift overlap under the guard triggers a language switch instead of Caps Lock")
    func shiftOverlapBelowGuard() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .shiftCapsLock))
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 1000)) == [])
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 1119)) == [.triggerLanguageSwitch])
        #expect(machine.userEngagedCaps == false)
    }

    @Test("Shift held for exactly the guard duration toggles Caps Lock")
    func shiftOverlapAtGuardBoundary() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .shiftCapsLock))
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 1000)) == [])
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 1120)) == [.setHardwareCapsLock(true)])
        #expect(machine.userEngagedCaps == true)

        #expect(machine.handle(.shiftTriggerPressed(nowMs: 2000)) == [])
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 2121)) == [.setHardwareCapsLock(false)])
        #expect(machine.userEngagedCaps == false)
    }

    @Test("Zero guard toggles Caps Lock immediately on Shift+Caps press")
    func zeroShiftOverlapGuard() {
        var machine = CapsLockStateMachine(
            config: CapsLockStateConfig(behavior: .shiftCapsLock, shiftOverlapGuardMs: 0)
        )
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 100)) == [.setHardwareCapsLock(true)])
        #expect(machine.userEngagedCaps == true)
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 150)) == [])
    }

    @Test("Solo press switches language and unlocks engaged Caps Lock when configured")
    func soloPressUnlocksCaps() {
        var machine = engagedCapsMachine()
        #expect(machine.userEngagedCaps == true)
        #expect(machine.handle(.soloTriggerPressed(nowMs: 300)) == [
            .setHardwareCapsLock(false),
            .triggerLanguageSwitch,
        ])
        #expect(machine.userEngagedCaps == false)
        #expect(machine.handle(.soloTriggerReleased(nowMs: 340)) == [])
    }

    @Test("Solo press keeps engaged Caps Lock when unlockOnSoloPress is false")
    func soloPressWithoutUnlock() {
        var machine = CapsLockStateMachine(
            config: CapsLockStateConfig(behavior: .shiftCapsLock, unlockOnSoloPress: false)
        )
        _ = machine.handle(.shiftTriggerPressed(nowMs: 0))
        _ = machine.handle(.shiftTriggerReleased(nowMs: 120))
        #expect(machine.handle(.soloTriggerPressed(nowMs: 500)) == [.triggerLanguageSwitch])
        #expect(machine.userEngagedCaps == true)
    }

    @Test("M1: unlockOnSoloPress is supported only in Tier 1 shiftCapsLock mode")
    func unlockOnSoloPressTierSupport() {
        let shiftConfig = CapsLockStateConfig(behavior: .shiftCapsLock, unlockOnSoloPress: true)
        let holdConfig = CapsLockStateConfig(behavior: .holdToLock, unlockOnSoloPress: true)
        let disabledConfig = CapsLockStateConfig(behavior: .disabled, unlockOnSoloPress: true)

        let tier0 = SwitchTier.tier0KernelDirect(targetKey: .f19, symbolicHotKeyID: 61)
        let tier1 = SwitchTier.tier1PulseBridge(triggerKey: .f19, pulseKey: .f18, symbolicHotKeyID: 60)
        let unavailable = SwitchTier.unavailable(reason: "occupied")

        #expect(shiftConfig.isUnlockOnSoloPressSupported(in: tier0) == false)
        #expect(shiftConfig.isUnlockOnSoloPressSupported(in: unavailable) == false)
        #expect(shiftConfig.isUnlockOnSoloPressSupported(in: tier1) == true)
        #expect(holdConfig.isUnlockOnSoloPressSupported(in: tier1) == false)
        #expect(disabledConfig.isUnlockOnSoloPressSupported(in: tier1) == false)
    }

    @Test("Hold-to-lock switches immediately, schedules hold timer, and cancels on early release")
    func holdToLockEarlyRelease() {
        var machine = CapsLockStateMachine(
            config: CapsLockStateConfig(behavior: .holdToLock, holdThresholdMs: 400)
        )
        #expect(machine.handle(.soloTriggerPressed(nowMs: 100)) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 1, delayMs: 400),
        ])
        #expect(machine.handle(.soloTriggerReleased(nowMs: 250)) == [.cancelHoldTimer])
        #expect(machine.handle(.holdTimerFired(generation: 1)) == [])
        #expect(machine.userEngagedCaps == false)
    }

    @Test("Custom holdThresholdMs (550ms) is propagated to scheduleHoldTimer")
    func customHoldThresholdMs() {
        var machine = CapsLockStateMachine(
            config: CapsLockStateConfig(behavior: .holdToLock, holdThresholdMs: 550)
        )
        #expect(machine.handle(.soloTriggerPressed(nowMs: 200, sourceID: "com.apple.keylayout.ABC")) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 1, delayMs: 550),
        ])
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 900, sourceID: "com.apple.keylayout.ABC")) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 2, delayMs: 550),
        ])
    }

    @Test("Hold timer toggles Caps Lock and reverts language only for matching generation")
    func holdToLockTimerFires() {
        var machine = CapsLockStateMachine(
            config: CapsLockStateConfig(behavior: .holdToLock, holdThresholdMs: 400)
        )
        #expect(machine.handle(.soloTriggerPressed(nowMs: 100)) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 1, delayMs: 400),
        ])
        #expect(machine.handle(.holdTimerFired(generation: 99)) == [])
        #expect(machine.userEngagedCaps == false)
        #expect(machine.handle(.holdTimerFired(generation: 1)) == [
            .setHardwareCapsLock(true),
            .triggerLanguageSwitch,
        ])
        #expect(machine.userEngagedCaps == true)
        #expect(machine.handle(.soloTriggerReleased(nowMs: 550)) == [])

        #expect(machine.handle(.soloTriggerPressed(nowMs: 700)) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 2, delayMs: 400),
        ])
        #expect(machine.handle(.holdTimerFired(generation: 2)) == [
            .setHardwareCapsLock(false),
            .triggerLanguageSwitch,
        ])
        #expect(machine.userEngagedCaps == false)
    }

    @Test("H5: Three-language (Japanese -> Korean -> English) hold confirmation directly restores original Japanese sourceID")
    func holdToLockThreeLanguagesRestoresOriginalSourceID() {
        let japaneseID = "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese"
        let koreanID = "com.apple.inputmethod.Korean.2SetKorean"
        let englishID = "com.apple.keylayout.ABC"

        var machine = CapsLockStateMachine(
            config: CapsLockStateConfig(behavior: .holdToLock, holdThresholdMs: 400)
        )

        // Start in Japanese.
        #expect(machine.handle(.inputSourceChanged(
            isLatin: false,
            hardwareCapsLockOn: false,
            sourceID: japaneseID
        )) == [])

        // Key-down immediately triggers a language switch (moving OS to Korean) and saves Japanese as original.
        #expect(machine.handle(.soloTriggerPressed(nowMs: 1000, sourceID: japaneseID)) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 1, delayMs: 400),
        ])

        // OS switches Japanese -> Korean while key is still held (and even if another notification reports English).
        #expect(machine.handle(.inputSourceChanged(
            isLatin: false,
            hardwareCapsLockOn: false,
            sourceID: koreanID
        )) == [])
        #expect(machine.handle(.inputSourceChanged(
            isLatin: true,
            hardwareCapsLockOn: false,
            sourceID: englishID
        )) == [])

        // At 400ms hold confirmation, machine MUST directly restore japaneseID instead of cycling forward.
        #expect(machine.handle(.holdTimerFired(generation: 1)) == [
            .setHardwareCapsLock(true),
            .restoreInputSource(sourceID: japaneseID),
        ])
        #expect(machine.userEngagedCaps == true)
    }

    @Test("Shift trigger also holds in holdToLock mode")
    func holdToLockShiftTrigger() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .holdToLock))
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 10)) == [
            .triggerLanguageSwitch,
            .scheduleHoldTimer(generation: 1, delayMs: 400),
        ])
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 50)) == [.cancelHoldTimer])
    }

    @Test("Korean to English transition with engaged Caps schedules restore and ignores stale generations")
    func restoreScheduleAndStaleTimers() {
        var machine = engagedCapsMachine()
        #expect(machine.userEngagedCaps == true)
        #expect(machine.handle(.inputSourceChanged(isLatin: false, hardwareCapsLockOn: false)) == [])
        #expect(machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: false)) == [
            .scheduleCapsRestore(generation: 1, delaysMs: [0, 50, 150]),
        ])
        #expect(machine.handle(.restoreTimerFired(generation: 0)) == [])
        #expect(machine.handle(.restoreTimerFired(generation: 1)) == [.setHardwareCapsLock(true)])
        #expect(machine.handle(.restoreTimerFired(generation: 1)) == [.setHardwareCapsLock(true)])

        #expect(machine.handle(.soloTriggerPressed(nowMs: 500)) == [
            .setHardwareCapsLock(false),
            .triggerLanguageSwitch,
        ])
        #expect(machine.handle(.restoreTimerFired(generation: 1)) == [])

        _ = machine.handle(.shiftTriggerPressed(nowMs: 600))
        _ = machine.handle(.shiftTriggerReleased(nowMs: 720))
        #expect(machine.userEngagedCaps == true)
        _ = machine.handle(.inputSourceChanged(isLatin: false, hardwareCapsLockOn: false))
        let actions = machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: false))
        guard actions.count == 1,
              case let .scheduleCapsRestore(generation: newGeneration, delaysMs: delays) = actions[0] else {
            Issue.record("Expected a new restore schedule, got \(actions)")
            return
        }
        #expect(newGeneration > 1)
        #expect(delays == [0, 50, 150])
        #expect(machine.handle(.restoreTimerFired(generation: 1)) == [])
        #expect(machine.handle(.restoreTimerFired(generation: newGeneration)) == [.setHardwareCapsLock(true)])
    }

    @Test("M4: Rapid English -> Korean switch within 150ms bumps restoreGeneration and invalidates pending Caps restore")
    func rapidReturnToKoreanInvalidatesPendingCapsRestore() {
        var machine = engagedCapsMachine()
        #expect(machine.userEngagedCaps == true)

        // Korean -> English schedules Caps restore generation 1 for [0, 50, 150]ms.
        #expect(machine.handle(.inputSourceChanged(isLatin: false, hardwareCapsLockOn: false)) == [])
        #expect(machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: false)) == [
            .scheduleCapsRestore(generation: 1, delaysMs: [0, 50, 150]),
        ])
        #expect(machine.restoreGeneration == 1)

        // 0ms timer fires while still in English -> restores Caps.
        #expect(machine.handle(.restoreTimerFired(generation: 1)) == [.setHardwareCapsLock(true)])

        // User switches back to Korean at 40ms (before 50ms and 150ms timers fire!).
        #expect(machine.handle(.inputSourceChanged(isLatin: false, hardwareCapsLockOn: false)) == [])
        #expect(machine.restoreGeneration == 2)

        // In-flight 50ms and 150ms timers from generation 1 MUST produce no hardware Caps Lock write.
        #expect(machine.handle(.restoreTimerFired(generation: 1)) == [])
    }

    @Test("Restore scheduling uses configured delays")
    func restoreScheduleUsesConfig() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(
            behavior: .shiftCapsLock,
            restoreDelaysMs: [0, 25]
        ))
        _ = machine.handle(.shiftTriggerPressed(nowMs: 0))
        _ = machine.handle(.shiftTriggerReleased(nowMs: 120))
        _ = machine.handle(.inputSourceChanged(isLatin: false, hardwareCapsLockOn: false))
        #expect(machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: false)) == [
            .scheduleCapsRestore(generation: 1, delaysMs: [0, 25]),
        ])
    }

    @Test("Stuck hardware Caps Lock is cleared when logical Caps Lock is off")
    func stuckCapsLockAutoClear() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .shiftCapsLock))
        #expect(machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: true)) == [
            .setHardwareCapsLock(false),
        ])
        #expect(machine.lastKnownHardwareCapsLockOn == false)
    }

    @Test("Engaged Caps Lock is not cleared as stuck while user engaged it")
    func engagedCapsNotTreatedAsStuck() {
        var machine = engagedCapsMachine()
        #expect(machine.handle(.inputSourceChanged(isLatin: false, hardwareCapsLockOn: true)) == [])
        #expect(machine.userEngagedCaps == true)
    }

    @Test("System wake while unlocked reapplies mapping and clears stuck hardware Caps Lock")
    func wakeWhileUnlocked() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .shiftCapsLock))
        #expect(machine.handle(.systemWake(hardwareCapsLockOn: true)) == [
            .setHardwareCapsLock(false),
            .reapplyMapping,
        ])
        #expect(machine.handle(.systemWake(hardwareCapsLockOn: false)) == [.reapplyMapping])
    }

    @Test("H3: Screen lock ignores .systemWake, input changes, and triggers until .screenUnlocked arrives")
    func screenLockDoesNotReactivateOnWakeUntilScreenUnlocked() {
        var machine = CapsLockStateMachine(config: CapsLockStateConfig(behavior: .holdToLock))
        _ = machine.handle(.soloTriggerPressed(nowMs: 0, sourceID: "com.apple.keylayout.ABC"))

        // Screen locks -> mapping suspended, timers dropped.
        #expect(machine.handle(.screenLocked) == [.temporarilySuspendMapping])
        #expect(machine.isScreenLocked == true)
        #expect(machine.handle(.holdTimerFired(generation: 1)) == [])

        // Display wakes AT the lock screen -> MUST NOT unlock, reapply mapping, or touch hardware Caps Lock!
        #expect(machine.handle(.systemWake(hardwareCapsLockOn: true)) == [])
        #expect(machine.isScreenLocked == true)

        // Input source changes or stray key events while locked MUST NOT touch hardware Caps Lock or mappings.
        #expect(machine.handle(.inputSourceChanged(isLatin: true, hardwareCapsLockOn: true)) == [])
        #expect(machine.handle(.soloTriggerPressed(nowMs: 200)) == [])
        #expect(machine.handle(.shiftTriggerPressed(nowMs: 300)) == [])
        #expect(machine.handle(.shiftTriggerReleased(nowMs: 500)) == [])
        #expect(machine.isScreenLocked == true)

        // Actual screen unlock arrives -> clears stuck hardware Caps Lock and reapplies mapping.
        #expect(machine.handle(.screenUnlocked(hardwareCapsLockOn: true)) == [
            .setHardwareCapsLock(false),
            .reapplyMapping,
        ])
        #expect(machine.isScreenLocked == false)
    }
}
