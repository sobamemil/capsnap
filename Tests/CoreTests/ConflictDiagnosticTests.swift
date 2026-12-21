import Testing
import Core

@Suite("ConflictDiagnostic")
struct ConflictDiagnosticTests {
    @Test("Clean snapshot produces no conflicts")
    func cleanSnapshot() {
        let items = ConflictDiagnostic.evaluate(SystemConflictSnapshot())
        #expect(items.isEmpty)
    }

    @Test("System modifier Caps Lock mapping is a blocker")
    func systemModifierMapping() {
        let snapshot = SystemConflictSnapshot(
            modifierMappedCapsLockDevices: ["Apple Internal Keyboard", "External USB Keyboard"]
        )
        let items = ConflictDiagnostic.evaluate(snapshot)
        #expect(items.count == 1)
        let item = items[0]
        #expect(item.kind == .systemModifierMapping)
        #expect(item.severity == .blocker)
        #expect(item.autoFixable == false)
        #expect(item.id == ConflictKind.systemModifierMapping.rawValue)
        #expect(item.detail.contains("Apple Internal Keyboard"))
        #expect(item.detail.contains("External USB Keyboard"))
    }

    @Test("Karabiner daemon or virtual keyboard triggers a blocker")
    func karabinerActive() {
        let daemonOnly = ConflictDiagnostic.evaluate(
            SystemConflictSnapshot(karabinerDaemonRunning: true)
        )
        #expect(daemonOnly.map(\.kind) == [.karabinerActive])
        #expect(daemonOnly[0].severity == .blocker)

        let virtualKeyboardOnly = ConflictDiagnostic.evaluate(
            SystemConflictSnapshot(karabinerVirtualKeyboardPresent: true)
        )
        #expect(virtualKeyboardOnly.map(\.kind) == [.karabinerActive])
        #expect(virtualKeyboardOnly[0].severity == .blocker)
    }

    @Test("H4: Unavailable hotkey/slot resolution is reported as a blocker")
    func resolutionUnavailableBlocker() {
        let items = ConflictDiagnostic.evaluate(
            SystemConflictSnapshot(
                resolutionUnavailableReason: "Slot 61 occupied without post-event permission"
            )
        )
        #expect(items.map(\.kind) == [.resolutionUnavailable])
        #expect(items[0].severity == .blocker)
        #expect(items[0].detail.contains("Slot 61"))
    }

    @Test("H4: Suspended external mapping device is reported as an auto-fixable warning")
    func externalMappingSuspendedWarning() {
        let items = ConflictDiagnostic.evaluate(
            SystemConflictSnapshot(
                suspendedExternalMappingDevices: ["Apple Internal Keyboard"]
            )
        )
        #expect(items.map(\.kind) == [.externalMappingSuspended])
        #expect(items[0].severity == .warning)
        #expect(items[0].autoFixable == true)
        #expect(items[0].detail.contains("Apple Internal Keyboard"))
    }

    @Test("Competing apps and native TIS Caps Lock switch are warnings")
    func competingAppsAndNativeSwitch() {
        let snapshot = SystemConflictSnapshot(
            runningCompetingApps: ["FOCD", "gksdud", "Keystone"],
            nativeTISRomanSwitchEnabled: true
        )
        let items = ConflictDiagnostic.evaluate(snapshot)
        #expect(items.map(\.kind) == [.competingAppRunning, .nativeCapsLockSwitchEnabled])
        #expect(items.allSatisfy { $0.severity == .warning })
        #expect(items[0].detail.contains("FOCD"))
        #expect(items[0].detail.contains("Keystone"))
    }

    @Test("Foreign Caps Lock user mappings are reported as warnings")
    func foreignUserMapping() {
        let mapping = KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f18)
        let items = ConflictDiagnostic.evaluate(
            SystemConflictSnapshot(foreignCapsLockUserMappings: [mapping])
        )
        #expect(items.map(\.kind) == [.foreignUserKeyMapping])
        #expect(items[0].severity == .warning)
        #expect(items[0].autoFixable == false)
    }

    @Test("Symbolic hotkey mismatch is auto-fixable info")
    func symbolicHotKeyMismatch() {
        let items = ConflictDiagnostic.evaluate(
            SystemConflictSnapshot(liveHotKeyMatchesPlan: false)
        )
        #expect(items.map(\.kind) == [.symbolicHotKeyMismatch])
        #expect(items[0].severity == .info)
        #expect(items[0].autoFixable == true)
    }

    @Test("All conflicts are sorted blocker, warning, then info with unique IDs")
    func severitySorting() {
        let snapshot = SystemConflictSnapshot(
            modifierMappedCapsLockDevices: ["Keyboard"],
            karabinerDaemonRunning: true,
            karabinerVirtualKeyboardPresent: true,
            runningCompetingApps: ["FOCD"],
            nativeTISRomanSwitchEnabled: true,
            foreignCapsLockUserMappings: [
                KeyMappingEntry(src: HIDUsage.capsLock, dst: HIDUsage.f19),
            ],
            liveHotKeyMatchesPlan: false,
            resolutionUnavailableReason: "All candidate function keys occupied",
            suspendedExternalMappingDevices: ["External Keyboard"]
        )
        let items = ConflictDiagnostic.evaluate(snapshot)
        #expect(items.count == 8)
        #expect(Set(items.map(\.id)).count == items.count)
        #expect(items.map(\.kind) == [
            .systemModifierMapping,
            .karabinerActive,
            .resolutionUnavailable,
            .competingAppRunning,
            .nativeCapsLockSwitchEnabled,
            .externalMappingSuspended,
            .foreignUserKeyMapping,
            .symbolicHotKeyMismatch,
        ])
        let ranks = items.map { item -> Int in
            switch item.severity {
            case .blocker: return 0
            case .warning: return 1
            case .info: return 2
            }
        }
        #expect(ranks == ranks.sorted())
    }
}
