/// How CapSnap represents itself in the macOS menu bar.
public enum MenuBarIconMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Monochrome `⇪` symbol. Default.
    case symbol
    /// Current input source label (`한` / `A`).
    case language
    /// Hide the menu bar item entirely.
    case hidden

    /// Default mode used when no stored value exists.
    public static let defaultValue: MenuBarIconMode = .symbol

    /// Decodes a persisted `UserDefaults` string, falling back to the default on missing or unknown values.
    public static func decodeOrDefault(_ rawValue: String?) -> MenuBarIconMode {
        guard let rawValue, let mode = MenuBarIconMode(rawValue: rawValue) else {
            return .symbol
        }
        return mode
    }
}

/// Visual theme rendered by the Caps Lock HUD overlay.
public enum HUDTheme: String, CaseIterable, Codable, Hashable, Sendable {
    /// Default monochrome capsule.
    case minimal
    /// Mechanical keyboard switcher look.
    case mechanicalSwitcher
    /// Airport split-flap display.
    case splitFlap
    /// Notch-attached mochi cat.
    case notchMochiCat
    /// Pixel-art shiba inu.
    case pixelShiba
    /// Soft mochi keycap.
    case mochiKeycap
    /// Vintage postage stamp.
    case postageStamp

    /// Default theme used when no stored value exists.
    public static let defaultValue: HUDTheme = .minimal

    /// Decodes a persisted `UserDefaults` string, falling back to the default on missing or unknown values.
    public static func decodeOrDefault(_ rawValue: String?) -> HUDTheme {
        guard let rawValue, let theme = HUDTheme(rawValue: rawValue) else {
            return .minimal
        }
        return theme
    }

    /// Whether the HUD visually attaches to the MacBook notch area.
    public var isNotchAttached: Bool {
        self == .notchMochiCat
    }

    /// Whether the theme's palette is built around warm tones.
    public var usesWarmPalette: Bool {
        switch self {
        case .minimal, .mechanicalSwitcher, .splitFlap:
            return false
        case .notchMochiCat, .pixelShiba, .mochiKeycap, .postageStamp:
            return true
        }
    }

    /// Human-readable Korean display name for settings UI.
    public var displayName: String {
        switch self {
        case .minimal: return "미니멀"
        case .mechanicalSwitcher: return "기계식 스위처"
        case .splitFlap: return "스플릿 플랩"
        case .notchMochiCat: return "노치 찹쌀떡 냥이"
        case .pixelShiba: return "픽셀 시바"
        case .mochiKeycap: return "모찌 키캡"
        case .postageStamp: return "우표 스탬프"
        }
    }
}

/// Feedback emitted whenever the input source switches.
public enum SwitchFeedbackMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// No sound or haptic feedback. Default.
    case none
    /// Play a switch sound only.
    case sound
    /// Trigger haptic feedback only.
    case haptic
    /// Play a switch sound and trigger haptic feedback.
    case soundAndHaptic

    /// Default mode used when no stored value exists.
    public static let defaultValue: SwitchFeedbackMode = .none

    /// Decodes a persisted `UserDefaults` string, falling back to the default on missing or unknown values.
    public static func decodeOrDefault(_ rawValue: String?) -> SwitchFeedbackMode {
        guard let rawValue, let mode = SwitchFeedbackMode(rawValue: rawValue) else {
            return .none
        }
        return mode
    }

    /// Whether this mode includes audible switch feedback.
    public var playsSound: Bool {
        switch self {
        case .none, .haptic:
            return false
        case .sound, .soundAndHaptic:
            return true
        }
    }

    /// Whether this mode includes haptic switch feedback.
    public var triggersHaptic: Bool {
        switch self {
        case .none, .sound:
            return false
        case .haptic, .soundAndHaptic:
            return true
        }
    }
}

/// Pure visibility policy for the HUD overlay.
public enum HUDDisplayPolicy {
    /// Returns whether the HUD should appear for a switch transition or settings preview.
    ///
    /// Previews always show so the user can immediately inspect the chosen theme, regardless
    /// of the HUD switch or fullscreen state. Regular transitions are hidden while the
    /// frontmost app is fullscreen when `hideInFullscreen` is enabled.
    public static func shouldShow(
        hudEnabled: Bool,
        hideInFullscreen: Bool,
        isFrontmostFullscreen: Bool,
        isPreview: Bool
    ) -> Bool {
        if isPreview {
            return true
        }
        return hudEnabled && !(hideInFullscreen && isFrontmostFullscreen)
    }
}

/// Outcome of deciding whether an incoming language HUD transition should be presented.
public struct HUDLanguageDecision: Equatable, Sendable {
    /// Whether the language HUD should replace the current HUD.
    public let shouldPresent: Bool
    /// Whether the caller must clear its pending paired Caps unlock language switch flag.
    public let consumesPairedLanguageSwitch: Bool

    public init(shouldPresent: Bool, consumesPairedLanguageSwitch: Bool) {
        self.shouldPresent = shouldPresent
        self.consumesPairedLanguageSwitch = consumesPairedLanguageSwitch
    }
}

/// Pure policy for suppressing duplicate language HUD transitions during a Caps Lock HUD burst.
public enum HUDLanguageSuppressionPolicy {
    /// Returns whether a language HUD should be presented for `newID` at `nowMs`.
    ///
    /// A language transition is treated as a duplicate when it arrives within `windowMs`
    /// after the last Caps Lock HUD and targets the same source ID that was already presented
    /// or pre-recorded as the restore target.
    public static func shouldPresentLanguageHUD(
        nowMs: UInt64,
        lastCapsHUDMs: UInt64,
        lastPresentedID: String?,
        newID: String,
        windowMs: UInt64
    ) -> Bool {
        decideLanguageHUD(
            nowMs: nowMs,
            lastCapsHUDMs: lastCapsHUDMs,
            lastPresentedID: lastPresentedID,
            newID: newID,
            pendingPairedSwitchAtMs: nil,
            windowMs: windowMs
        ).shouldPresent
    }

    /// Decides whether to present a language HUD and whether to consume a pending paired Caps unlock switch.
    ///
    /// A paired switch emitted alongside Caps unlock is consumed once when its notification arrives
    /// within `windowMs`. An expired paired switch is cleared and the notification is presented.
    public static func decideLanguageHUD(
        nowMs: UInt64,
        lastCapsHUDMs: UInt64,
        lastPresentedID: String?,
        newID: String,
        pendingPairedSwitchAtMs: UInt64?,
        windowMs: UInt64
    ) -> HUDLanguageDecision {
        if let pairedAt = pendingPairedSwitchAtMs {
            let pairedWithinWindow = nowMs >= pairedAt
                && (nowMs - pairedAt) <= windowMs
            return HUDLanguageDecision(
                shouldPresent: !pairedWithinWindow,
                consumesPairedLanguageSwitch: true
            )
        }
        let withinCapsHUDBurst = nowMs >= lastCapsHUDMs
            && (nowMs - lastCapsHUDMs) <= windowMs
        let isDuplicateOfLastPresented = (lastPresentedID == newID)
        return HUDLanguageDecision(
            shouldPresent: !(withinCapsHUDBurst && isDuplicateOfLastPresented),
            consumesPairedLanguageSwitch: false
        )
    }
}
