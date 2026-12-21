/// User-selected Caps Lock behavior mode.
public enum CapsLockBehavior: String, CaseIterable, Codable, Hashable, Sendable {
    /// Tap Caps Lock to switch language; Shift+Caps Lock locks Caps.
    case shiftCapsLock
    /// Tap Caps Lock to switch language; hardware Caps Lock is fully disabled.
    case disabled
    /// Key-down switches language immediately; holding locks Caps and reverts language.
    case holdToLock
}

/// Resolution tier used to trigger the input-source hotkey.
public enum SwitchTier: Equatable, Sendable {
    case tier0KernelDirect(targetKey: TargetFunctionKey, symbolicHotKeyID: Int)
    case tier1PulseBridge(
        triggerKey: TargetFunctionKey,
        pulseKey: TargetFunctionKey,
        symbolicHotKeyID: Int
    )
    case unavailable(reason: String)
}

/// Result of resolving the best available switching strategy.
public struct SwitchResolution: Equatable, Sendable {
    public var tier: SwitchTier
    public var requiresPostEventPermission: Bool
    public var fallbackReason: String?

    public init(
        tier: SwitchTier,
        requiresPostEventPermission: Bool,
        fallbackReason: String? = nil
    ) {
        self.tier = tier
        self.requiresPostEventPermission = requiresPostEventPermission
        self.fallbackReason = fallbackReason
    }
}

/// Pure resolver that picks Tier 0, Tier 1, or `.unavailable` without touching OS state.
public enum SwitchModeResolver {
    public static let tier0SymbolicHotKeyID = 61
    public static let tier1SymbolicHotKeyID = 60

    public static func resolve(
        enabledInputSourceCount: Int,
        capsBehavior: CapsLockBehavior,
        occupiedHotKeyKeyCodes: Set<UInt16>,
        slot61OccupiedByOther: Bool,
        slot60OccupiedByOther: Bool = false,
        hasPostEventPermission: Bool
    ) -> SwitchResolution {
        let availableKeys = TargetFunctionKey.allCases.filter {
            !occupiedHotKeyKeyCodes.contains($0.virtualKeyCode)
        }

        if availableKeys.isEmpty {
            let reason = "사용 가능한 후보 기능키(F19, F18, F17, F16, F13)가 모두 다른 단축키에 점유되어 있습니다."
            return SwitchResolution(
                tier: .unavailable(reason: reason),
                requiresPostEventPermission: false,
                fallbackReason: reason
            )
        }

        let tier0Eligible = enabledInputSourceCount <= 2
            && capsBehavior != .holdToLock
            && !slot61OccupiedByOther

        if tier0Eligible {
            return SwitchResolution(
                tier: .tier0KernelDirect(
                    targetKey: availableKeys[0],
                    symbolicHotKeyID: tier0SymbolicHotKeyID
                ),
                requiresPostEventPermission: false,
                fallbackReason: nil
            )
        }

        if !slot60OccupiedByOther && hasPostEventPermission && availableKeys.count >= 2 {
            return SwitchResolution(
                tier: .tier1PulseBridge(
                    triggerKey: availableKeys[0],
                    pulseKey: availableKeys[1],
                    symbolicHotKeyID: tier1SymbolicHotKeyID
                ),
                requiresPostEventPermission: true,
                fallbackReason: nil
            )
        }

        // H4: Never overwrite slot 61 or slot 60 when occupied by an external shortcut.
        if slot61OccupiedByOther {
            var reasons: [String] = ["입력 소스 단축키 61번 슬롯이 외부 단축키에 점유되어 있습니다"]
            if slot60OccupiedByOther {
                reasons.append("입력 소스 단축키 60번 슬롯도 외부 단축키에 점유되어 있습니다")
            }
            if !hasPostEventPermission {
                reasons.append("Tier 1 전환에 필요한 이벤트 전송(PostEvent) 권한이 없습니다")
            }
            if availableKeys.count < 2 {
                reasons.append("비점유 후보 기능키가 2개 미만입니다")
            }
            let reason = reasons.joined(separator: " · ")
            return SwitchResolution(
                tier: .unavailable(reason: reason),
                requiresPostEventPermission: !slot60OccupiedByOther && !hasPostEventPermission,
                fallbackReason: reason
            )
        }

        var reasons: [String] = []
        if slot60OccupiedByOther {
            reasons.append("symbolic hotkey slot 60 is occupied by an external shortcut")
        }
        if !hasPostEventPermission {
            reasons.append("post-event permission is unavailable")
        }
        if availableKeys.count < 2 {
            reasons.append("fewer than two unoccupied function keys are available")
        }
        let reason = "Tier 1 pulse bridge unavailable because \(reasons.joined(separator: " and ")); fell back to Tier 0 kernel-direct hotkey."
        return SwitchResolution(
            tier: .tier0KernelDirect(
                targetKey: availableKeys[0],
                symbolicHotKeyID: tier0SymbolicHotKeyID
            ),
            requiresPostEventPermission: false,
            fallbackReason: reason
        )
    }
}
