import Testing
import Core

@Suite("SwitchModeResolver")
struct SwitchModeResolverTests {
    @Test("Tier 0 is selected for two input sources in shiftCapsLock mode")
    func tier0Default() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: false,
            hasPostEventPermission: false
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f19, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason == nil)
    }

    @Test("Tier 0 skips occupied function keys in priority order")
    func tier0SkipsOccupiedKeys() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 1,
            capsBehavior: .disabled,
            occupiedHotKeyKeyCodes: [TargetFunctionKey.f19.virtualKeyCode, TargetFunctionKey.f18.virtualKeyCode],
            slot61OccupiedByOther: false,
            hasPostEventPermission: false
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f17, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason == nil)
    }

    @Test("Three or more input sources require Tier 1 when permission is available")
    func tier1ManyInputSources() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 3,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: false,
            hasPostEventPermission: true
        )
        #expect(result.tier == .tier1PulseBridge(triggerKey: .f19, pulseKey: .f18, symbolicHotKeyID: 60))
        #expect(result.requiresPostEventPermission)
        #expect(result.fallbackReason == nil)
    }

    @Test("holdToLock always requires Tier 1 when permission is available")
    func tier1HoldToLock() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 1,
            capsBehavior: .holdToLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: false,
            hasPostEventPermission: true
        )
        #expect(result.tier == .tier1PulseBridge(triggerKey: .f19, pulseKey: .f18, symbolicHotKeyID: 60))
        #expect(result.requiresPostEventPermission)
    }

    @Test("Slot 61 occupied by another app requires Tier 1 when permission is granted")
    func tier1Slot61Occupied() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: true,
            hasPostEventPermission: true
        )
        #expect(result.tier == .tier1PulseBridge(triggerKey: .f19, pulseKey: .f18, symbolicHotKeyID: 60))
        #expect(result.requiresPostEventPermission)
    }

    @Test("Tier 1 falls back safely to Tier 0 without post-event permission when slot 61 is free")
    func tier1PermissionFallback() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 4,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [TargetFunctionKey.f19.virtualKeyCode],
            slot61OccupiedByOther: false,
            hasPostEventPermission: false
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f18, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason?.contains("permission") == true)
    }

    @Test("Tier 1 with fewer than two free function keys falls back to Tier 0 when slot 61 is free")
    func tier1InsufficientKeys() {
        let occupied = Set(TargetFunctionKey.allCases.dropFirst().map(\.virtualKeyCode))
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 3,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: occupied,
            slot61OccupiedByOther: false,
            hasPostEventPermission: true
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f19, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason?.contains("function keys") == true)
    }

    @Test("H4: All candidate function keys occupied returns .unavailable instead of forcibly overwriting F19")
    func allFunctionKeysOccupiedReturnsUnavailable() {
        let occupied = Set(TargetFunctionKey.allCases.map(\.virtualKeyCode))
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: occupied,
            slot61OccupiedByOther: false,
            hasPostEventPermission: false
        )
        guard case .unavailable(let reason) = result.tier else {
            Issue.record("Expected .unavailable when all function keys are occupied, got \(result.tier)")
            return
        }
        #expect(!reason.isEmpty)
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason == reason)
    }

    @Test("H4: Slot 61 occupied without post-event permission returns .unavailable instead of clobbering slot 61")
    func slot61OccupiedWithoutPermissionReturnsUnavailable() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: true,
            hasPostEventPermission: false
        )
        guard case .unavailable(let reason) = result.tier else {
            Issue.record("Expected .unavailable when slot 61 is occupied without PostEvent permission, got \(result.tier)")
            return
        }
        #expect(!reason.isEmpty)
        #expect(result.requiresPostEventPermission == true)
    }

    @Test("H4: Slot 61 occupied with only one free function key returns .unavailable even with permission")
    func slot61OccupiedWithSingleFreeKeyReturnsUnavailable() {
        let occupied = Set(TargetFunctionKey.allCases.dropFirst().map(\.virtualKeyCode))
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: occupied,
            slot61OccupiedByOther: true,
            hasPostEventPermission: true
        )
        guard case .unavailable(let reason) = result.tier else {
            Issue.record("Expected .unavailable when slot 61 is occupied and Tier 1 lacks 2 keys, got \(result.tier)")
            return
        }
        #expect(!reason.isEmpty)
        #expect(result.requiresPostEventPermission == false)
    }

    @Test("H4: Both slot 61 and slot 60 occupied by external shortcuts returns .unavailable without overwriting slot 60")
    func bothSlot61AndSlot60OccupiedReturnsUnavailable() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: true,
            slot60OccupiedByOther: true,
            hasPostEventPermission: true
        )
        guard case .unavailable(let reason) = result.tier else {
            Issue.record("Expected .unavailable when both slot 61 and slot 60 are occupied, got \(result.tier)")
            return
        }
        #expect(reason.contains("61"))
        #expect(reason.contains("60"))
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason == reason)
    }

    @Test("H4: Slot 60 occupied falls back safely to Tier 0 on free slot 61 instead of overwriting slot 60")
    func slot60OccupiedFallsBackToFreeSlot61() {
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 3,
            capsBehavior: .holdToLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: false,
            slot60OccupiedByOther: true,
            hasPostEventPermission: true
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f19, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
        #expect(result.fallbackReason?.contains("slot 60") == true)
    }

    @Test("macOS factory default slots 60 and 61 do not block Tier 0")
    func factoryDefaultSlotsAllowTier0() {
        let slot60Spec = SymbolicHotKeyPlanner.factoryDefaultSpec(for: .selectPrevious)
        let slot61Spec = SymbolicHotKeyPlanner.factoryDefaultSpec(for: .selectNext)
        let slot60Occupied = SymbolicHotKeyPlanner.isOccupiedByOther(
            slot: .selectPrevious,
            spec: slot60Spec,
            isManagedByCapSnap: false
        )
        let slot61Occupied = SymbolicHotKeyPlanner.isOccupiedByOther(
            slot: .selectNext,
            spec: slot61Spec,
            isManagedByCapSnap: false
        )
        #expect(!slot60Occupied)
        #expect(!slot61Occupied)

        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: slot61Occupied,
            slot60OccupiedByOther: slot60Occupied,
            hasPostEventPermission: false
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f19, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
    }

    @Test("Custom Cmd+Opt+K on slot 61 remains protected as external occupancy")
    func customSlot61ShortcutIsProtected() {
        let cmdOptK = SymbolicHotKeySpec(
            enabled: true,
            charCode: 107,
            keyCode: 40,
            modifiers: 1572864
        )
        let slot61Occupied = SymbolicHotKeyPlanner.isOccupiedByOther(
            slot: .selectNext,
            spec: cmdOptK,
            isManagedByCapSnap: false
        )
        #expect(slot61Occupied)

        let blocked = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: slot61Occupied,
            hasPostEventPermission: false
        )
        guard case .unavailable = blocked.tier else {
            Issue.record("Expected .unavailable when slot 61 has a custom shortcut, got \(blocked.tier)")
            return
        }

        let tier1 = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: [],
            slot61OccupiedByOther: slot61Occupied,
            hasPostEventPermission: true
        )
        #expect(tier1.tier == .tier1PulseBridge(triggerKey: .f19, pulseKey: .f18, symbolicHotKeyID: 60))
    }

    @Test("Media keys mapped to F16/F17/F18 leave F19 free for Tier 0")
    func mediaKeyDestinationsKeepF19Available() {
        let occupied: Set<UInt16> = [
            TargetFunctionKey.f16.virtualKeyCode,
            TargetFunctionKey.f17.virtualKeyCode,
            TargetFunctionKey.f18.virtualKeyCode,
        ]
        let result = SwitchModeResolver.resolve(
            enabledInputSourceCount: 2,
            capsBehavior: .shiftCapsLock,
            occupiedHotKeyKeyCodes: occupied,
            slot61OccupiedByOther: false,
            hasPostEventPermission: false
        )
        #expect(result.tier == .tier0KernelDirect(targetKey: .f19, symbolicHotKeyID: 61))
        #expect(result.requiresPostEventPermission == false)
    }
}
