/// Severity used to sort diagnostic findings.
public enum ConflictSeverity: String, Codable, Hashable, CaseIterable, Sendable {
    case blocker
    case warning
    case info
}

/// Categories of conflicts that can interfere with 0ms Caps Lock switching.
public enum ConflictKind: String, Codable, Hashable, CaseIterable, Sendable {
    case systemModifierMapping
    case karabinerActive
    case resolutionUnavailable
    case competingAppRunning
    case nativeCapsLockSwitchEnabled
    case externalMappingSuspended
    case foreignUserKeyMapping
    case symbolicHotKeyMismatch
}

/// A single user-facing diagnostic item.
public struct ConflictItem: Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: ConflictKind
    public var severity: ConflictSeverity
    public var title: String
    public var detail: String
    public var remediation: String
    public var autoFixable: Bool

    public init(
        id: String,
        kind: ConflictKind,
        severity: ConflictSeverity,
        title: String,
        detail: String,
        remediation: String,
        autoFixable: Bool
    ) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.title = title
        self.detail = detail
        self.remediation = remediation
        self.autoFixable = autoFixable
    }
}

/// Snapshot of system conditions gathered outside the pure Core layer.
public struct SystemConflictSnapshot: Equatable, Sendable {
    public var modifierMappedCapsLockDevices: [String]
    public var karabinerDaemonRunning: Bool
    public var karabinerVirtualKeyboardPresent: Bool
    public var runningCompetingApps: [String]
    public var nativeTISRomanSwitchEnabled: Bool
    public var foreignCapsLockUserMappings: [KeyMappingEntry]
    public var liveHotKeyMatchesPlan: Bool
    public var resolutionUnavailableReason: String?
    public var suspendedExternalMappingDevices: [String]

    public init(
        modifierMappedCapsLockDevices: [String] = [],
        karabinerDaemonRunning: Bool = false,
        karabinerVirtualKeyboardPresent: Bool = false,
        runningCompetingApps: [String] = [],
        nativeTISRomanSwitchEnabled: Bool = false,
        foreignCapsLockUserMappings: [KeyMappingEntry] = [],
        liveHotKeyMatchesPlan: Bool = true,
        resolutionUnavailableReason: String? = nil,
        suspendedExternalMappingDevices: [String] = []
    ) {
        self.modifierMappedCapsLockDevices = modifierMappedCapsLockDevices
        self.karabinerDaemonRunning = karabinerDaemonRunning
        self.karabinerVirtualKeyboardPresent = karabinerVirtualKeyboardPresent
        self.runningCompetingApps = runningCompetingApps
        self.nativeTISRomanSwitchEnabled = nativeTISRomanSwitchEnabled
        self.foreignCapsLockUserMappings = foreignCapsLockUserMappings
        self.liveHotKeyMatchesPlan = liveHotKeyMatchesPlan
        self.resolutionUnavailableReason = resolutionUnavailableReason
        self.suspendedExternalMappingDevices = suspendedExternalMappingDevices
    }
}

/// Pure evaluator that converts a snapshot into severity-sorted conflict items.
public enum ConflictDiagnostic {
    public static func evaluate(_ snapshot: SystemConflictSnapshot) -> [ConflictItem] {
        var raw: [ConflictItem] = []

        if !snapshot.modifierMappedCapsLockDevices.isEmpty {
            let devices = snapshot.modifierMappedCapsLockDevices.joined(separator: ", ")
            raw.append(ConflictItem(
                id: ConflictKind.systemModifierMapping.rawValue,
                kind: .systemModifierMapping,
                severity: .blocker,
                title: "System Caps Lock modifier mapping detected",
                detail: "Caps Lock is remapped at the system modifier layer on: \(devices). CapSnap cannot observe raw Caps Lock events reliably.",
                remediation: "Open System Settings > Keyboard > Keyboard Shortcuts > Modifier Keys and restore Caps Lock for the listed keyboards.",
                autoFixable: false
            ))
        }

        if snapshot.karabinerDaemonRunning || snapshot.karabinerVirtualKeyboardPresent {
            var details: [String] = []
            if snapshot.karabinerDaemonRunning {
                details.append("Karabiner daemon is running")
            }
            if snapshot.karabinerVirtualKeyboardPresent {
                details.append("Karabiner virtual keyboard is present")
            }
            raw.append(ConflictItem(
                id: ConflictKind.karabinerActive.rawValue,
                kind: .karabinerActive,
                severity: .blocker,
                title: "Karabiner Elements is active",
                detail: "\(details.joined(separator: "; ")). Karabiner intercepts Caps Lock and function keys before CapSnap.",
                remediation: "Quit Karabiner Elements and disable its driver, or remove CapSnap's Caps Lock remapping rules from Karabiner.",
                autoFixable: false
            ))
        }

        if let unavailableReason = snapshot.resolutionUnavailableReason, !unavailableReason.isEmpty {
            raw.append(ConflictItem(
                id: ConflictKind.resolutionUnavailable.rawValue,
                kind: .resolutionUnavailable,
                severity: .blocker,
                title: "Cannot apply non-conflicting hotkey or mapping",
                detail: unavailableReason,
                remediation: "Free an occupied function key or shortcut slot, or grant post-event permission for Tier 1.",
                autoFixable: false
            ))
        }

        if !snapshot.runningCompetingApps.isEmpty {
            let apps = snapshot.runningCompetingApps.joined(separator: ", ")
            raw.append(ConflictItem(
                id: ConflictKind.competingAppRunning.rawValue,
                kind: .competingAppRunning,
                severity: .warning,
                title: "Competing input-switcher apps are running",
                detail: "Detected competing apps: \(apps). They may switch input sources or intercept Caps Lock at the same time.",
                remediation: "Quit the competing input-switcher apps while using CapSnap.",
                autoFixable: false
            ))
        }

        if snapshot.nativeTISRomanSwitchEnabled {
            raw.append(ConflictItem(
                id: ConflictKind.nativeCapsLockSwitchEnabled.rawValue,
                kind: .nativeCapsLockSwitchEnabled,
                severity: .warning,
                title: "Native Caps Lock input switching is enabled",
                detail: "macOS TISRomanSwitchState is set to 1, so the system also switches input sources on Caps Lock.",
                remediation: "Turn off 'Use Caps Lock to switch to and from ABC' in System Settings > Keyboard > Input Sources.",
                autoFixable: false
            ))
        }

        if !snapshot.suspendedExternalMappingDevices.isEmpty {
            let devices = snapshot.suspendedExternalMappingDevices.joined(separator: ", ")
            raw.append(ConflictItem(
                id: ConflictKind.externalMappingSuspended.rawValue,
                kind: .externalMappingSuspended,
                severity: .warning,
                title: "External user key mapping change preserved",
                detail: "Automatic management was suspended on \(devices) to avoid overwriting an external user mapping.",
                remediation: "Use Recover Now in CapSnap if you want to explicitly reapply CapSnap's mapping.",
                autoFixable: true
            ))
        }

        if !snapshot.foreignCapsLockUserMappings.isEmpty {
            let mappings = snapshot.foreignCapsLockUserMappings.map {
                "0x\(String($0.src, radix: 16)) -> 0x\(String($0.dst, radix: 16))"
            }.joined(separator: ", ")
            raw.append(ConflictItem(
                id: ConflictKind.foreignUserKeyMapping.rawValue,
                kind: .foreignUserKeyMapping,
                severity: .warning,
                title: "Foreign Caps Lock user key mapping detected",
                detail: "Existing HID user key mappings touch Caps Lock or target keys: \(mappings).",
                remediation: "Review the conflicting mapping in your keyboard remapping tool or explicitly reapply CapSnap's mapping.",
                autoFixable: false
            ))
        }

        if !snapshot.liveHotKeyMatchesPlan {
            raw.append(ConflictItem(
                id: ConflictKind.symbolicHotKeyMismatch.rawValue,
                kind: .symbolicHotKeyMismatch,
                severity: .info,
                title: "Symbolic hotkey differs from CapSnap plan",
                detail: "The live input-source symbolic hotkey does not match the key and modifiers planned by CapSnap.",
                remediation: "Reapply the symbolic hotkey from CapSnap to restore the planned binding.",
                autoFixable: true
            ))
        }

        let ranked = raw.enumerated().sorted { lhs, rhs in
            let leftRank = severityRank(lhs.element.severity)
            let rightRank = severityRank(rhs.element.severity)
            if leftRank != rightRank {
                return leftRank < rightRank
            }
            return lhs.offset < rhs.offset
        }
        return ranked.map(\.element)
    }

    private static func severityRank(_ severity: ConflictSeverity) -> Int {
        switch severity {
        case .blocker: return 0
        case .warning: return 1
        case .info: return 2
        }
    }
}
