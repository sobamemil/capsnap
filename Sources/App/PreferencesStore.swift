import Core
import Darwin
import Foundation
import Observation

@MainActor
@Observable
final class PreferencesStore {
    static let shared = PreferencesStore()

    private enum Keys {
        static let capsBehavior = "capsBehavior"
        static let holdThresholdMs = "holdThresholdMs"
        static let shiftOverlapGuardMs = "shiftOverlapGuardMs"
        static let unlockOnSoloPress = "unlockOnSoloPress"
        static let hudEnabled = "hudEnabled"
        static let hudTheme = "hudTheme"
        static let hideHUDInFullscreen = "hideHUDInFullscreen"
        static let feedbackMode = "feedbackMode"
        static let menuBarIconMode = "menuBarIconMode"
        static let autoSanitizeStuckCaps = "autoSanitizeStuckCaps"
        static let hasCompletedWizard = "hasCompletedWizard"
        static let mappingUndoRecords = "crashRecovery.mappingUndoRecords"
        static let symbolicHotKeyBackups = "crashRecovery.symbolicHotKeyBackups"
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    @ObservationIgnored
    var onPreferencesChanged: (() -> Void)?

    @ObservationIgnored
    var onDisplayPreferencesChanged: (() -> Void)?

    var capsBehavior: CapsLockBehavior {
        didSet {
            guard capsBehavior != oldValue else { return }
            defaults.set(capsBehavior.rawValue, forKey: Keys.capsBehavior)
            onPreferencesChanged?()
        }
    }

    var holdThresholdMs: UInt64 {
        didSet {
            let clamped = min(max(holdThresholdMs, 250), 700)
            if holdThresholdMs != clamped {
                holdThresholdMs = clamped
                return
            }
            guard holdThresholdMs != oldValue else { return }
            defaults.set(Int(holdThresholdMs), forKey: Keys.holdThresholdMs)
            onPreferencesChanged?()
        }
    }

    var shiftOverlapGuardMs: UInt64 {
        didSet {
            let clamped = min(shiftOverlapGuardMs, 250)
            if shiftOverlapGuardMs != clamped {
                shiftOverlapGuardMs = clamped
                return
            }
            guard shiftOverlapGuardMs != oldValue else { return }
            defaults.set(Int(shiftOverlapGuardMs), forKey: Keys.shiftOverlapGuardMs)
            onPreferencesChanged?()
        }
    }

    var unlockOnSoloPress: Bool {
        didSet {
            guard unlockOnSoloPress != oldValue else { return }
            defaults.set(unlockOnSoloPress, forKey: Keys.unlockOnSoloPress)
            onPreferencesChanged?()
        }
    }

    var hudEnabled: Bool {
        didSet {
            guard hudEnabled != oldValue else { return }
            defaults.set(hudEnabled, forKey: Keys.hudEnabled)
            onDisplayPreferencesChanged?()
        }
    }

    var hudTheme: HUDTheme {
        didSet {
            guard hudTheme != oldValue else { return }
            defaults.set(hudTheme.rawValue, forKey: Keys.hudTheme)
            onDisplayPreferencesChanged?()
        }
    }

    var hideHUDInFullscreen: Bool {
        didSet {
            guard hideHUDInFullscreen != oldValue else { return }
            defaults.set(hideHUDInFullscreen, forKey: Keys.hideHUDInFullscreen)
            onDisplayPreferencesChanged?()
        }
    }

    var feedbackMode: SwitchFeedbackMode {
        didSet {
            guard feedbackMode != oldValue else { return }
            defaults.set(feedbackMode.rawValue, forKey: Keys.feedbackMode)
        }
    }

    var menuBarIconMode: MenuBarIconMode {
        didSet {
            guard menuBarIconMode != oldValue else { return }
            defaults.set(menuBarIconMode.rawValue, forKey: Keys.menuBarIconMode)
        }
    }

    var autoSanitizeStuckCaps: Bool {
        didSet {
            guard autoSanitizeStuckCaps != oldValue else { return }
            defaults.set(autoSanitizeStuckCaps, forKey: Keys.autoSanitizeStuckCaps)
            onPreferencesChanged?()
        }
    }

    var hasCompletedWizard: Bool {
        didSet {
            guard hasCompletedWizard != oldValue else { return }
            defaults.set(hasCompletedWizard, forKey: Keys.hasCompletedWizard)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawBehavior = defaults.string(forKey: Keys.capsBehavior),
           let parsed = CapsLockBehavior(rawValue: rawBehavior) {
            self.capsBehavior = parsed
        } else {
            self.capsBehavior = .shiftCapsLock
        }

        if defaults.object(forKey: Keys.holdThresholdMs) != nil {
            let stored = max(0, defaults.integer(forKey: Keys.holdThresholdMs))
            self.holdThresholdMs = min(max(UInt64(stored), 250), 700)
        } else {
            self.holdThresholdMs = 400
        }

        if defaults.object(forKey: Keys.shiftOverlapGuardMs) != nil {
            let stored = max(0, defaults.integer(forKey: Keys.shiftOverlapGuardMs))
            self.shiftOverlapGuardMs = min(UInt64(stored), 250)
        } else {
            self.shiftOverlapGuardMs = 120
        }

        if defaults.object(forKey: Keys.unlockOnSoloPress) != nil {
            self.unlockOnSoloPress = defaults.bool(forKey: Keys.unlockOnSoloPress)
        } else {
            self.unlockOnSoloPress = true
        }

        if defaults.object(forKey: Keys.hudEnabled) != nil {
            self.hudEnabled = defaults.bool(forKey: Keys.hudEnabled)
        } else {
            self.hudEnabled = true
        }

        self.hudTheme = HUDTheme.decodeOrDefault(defaults.string(forKey: Keys.hudTheme))

        if defaults.object(forKey: Keys.hideHUDInFullscreen) != nil {
            self.hideHUDInFullscreen = defaults.bool(forKey: Keys.hideHUDInFullscreen)
        } else {
            self.hideHUDInFullscreen = true
        }

        self.feedbackMode = SwitchFeedbackMode.decodeOrDefault(defaults.string(forKey: Keys.feedbackMode))
        self.menuBarIconMode = MenuBarIconMode.decodeOrDefault(defaults.string(forKey: Keys.menuBarIconMode))

        if defaults.object(forKey: Keys.autoSanitizeStuckCaps) != nil {
            self.autoSanitizeStuckCaps = defaults.bool(forKey: Keys.autoSanitizeStuckCaps)
        } else {
            self.autoSanitizeStuckCaps = true
        }

        if defaults.object(forKey: Keys.hasCompletedWizard) != nil {
            self.hasCompletedWizard = defaults.bool(forKey: Keys.hasCompletedWizard)
        } else {
            self.hasCompletedWizard = false
        }
    }

    func makeStateConfig() -> CapsLockStateConfig {
        CapsLockStateConfig(
            behavior: capsBehavior,
            holdThresholdMs: holdThresholdMs,
            shiftOverlapGuardMs: shiftOverlapGuardMs,
            unlockOnSoloPress: unlockOnSoloPress
        )
    }

    // MARK: - Crash Recovery Persistence

    func loadUndoRecords() -> [MappingUndoRecord] {
        guard let data = defaults.data(forKey: Keys.mappingUndoRecords) else {
            return []
        }
        return (try? JSONDecoder().decode([MappingUndoRecord].self, from: data)) ?? []
    }

    func saveUndoRecords(_ records: [MappingUndoRecord]) {
        if records.isEmpty {
            defaults.removeObject(forKey: Keys.mappingUndoRecords)
            return
        }
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Keys.mappingUndoRecords)
        }
    }

    func clearUndoRecords() {
        defaults.removeObject(forKey: Keys.mappingUndoRecords)
    }

    func loadSymbolicHotKeyBackups() -> [SymbolicHotKeyBackup] {
        guard let data = defaults.data(forKey: Keys.symbolicHotKeyBackups) else {
            return []
        }
        if let list = try? JSONDecoder().decode([SymbolicHotKeyBackup].self, from: data) {
            return list
        }
        if let single = try? JSONDecoder().decode(SymbolicHotKeyBackup.self, from: data) {
            return [single]
        }
        return []
    }

    func saveSymbolicHotKeyBackups(_ backups: [SymbolicHotKeyBackup]) {
        if backups.isEmpty {
            defaults.removeObject(forKey: Keys.symbolicHotKeyBackups)
            return
        }
        if let data = try? JSONEncoder().encode(backups) {
            defaults.set(data, forKey: Keys.symbolicHotKeyBackups)
        }
    }

    func clearSymbolicHotKeyBackups() {
        defaults.removeObject(forKey: Keys.symbolicHotKeyBackups)
    }

    // MARK: - Boot Session UUID

    func currentBootSessionUUID() -> String {
        Self.fetchBootSessionUUID()
    }

    static func fetchBootSessionUUID() -> String {
        var size: Int = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else {
            return "unknown-boot-session"
        }
        var buffer = [CChar](repeating: 0, count: size + 1)
        let status = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            guard let baseAddress = ptr.baseAddress else { return -1 }
            return sysctlbyname("kern.bootsessionuuid", baseAddress, &size, nil, 0)
        }
        guard status == 0 else {
            return "unknown-boot-session"
        }
        let utf8Bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let uuid = String(decoding: utf8Bytes, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return uuid.isEmpty ? "unknown-boot-session" : uuid
    }
}
