import Foundation
import Testing
import Core

@Suite("AppearancePreferences")
struct AppearancePreferencesTests {
    // MARK: - Raw values and Codable round trips

    @Test("MenuBarIconMode raw values, order, and Codable round trip")
    func menuBarIconModeRoundTrip() throws {
        #expect(MenuBarIconMode.allCases == [.symbol, .language, .hidden])
        #expect(MenuBarIconMode.symbol.rawValue == "symbol")
        #expect(MenuBarIconMode.language.rawValue == "language")
        #expect(MenuBarIconMode.hidden.rawValue == "hidden")

        for mode in MenuBarIconMode.allCases {
            #expect(MenuBarIconMode(rawValue: mode.rawValue) == mode)
            let data = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(MenuBarIconMode.self, from: data)
            #expect(decoded == mode)
        }
    }

    @Test("HUDTheme raw values, order, and Codable round trip")
    func hudThemeRoundTrip() throws {
        #expect(HUDTheme.allCases == [
            .minimal,
            .mechanicalSwitcher,
            .splitFlap,
            .notchMochiCat,
            .pixelShiba,
            .mochiKeycap,
            .postageStamp,
        ])
        let expectedRawValues: [(HUDTheme, String)] = [
            (.minimal, "minimal"),
            (.mechanicalSwitcher, "mechanicalSwitcher"),
            (.splitFlap, "splitFlap"),
            (.notchMochiCat, "notchMochiCat"),
            (.pixelShiba, "pixelShiba"),
            (.mochiKeycap, "mochiKeycap"),
            (.postageStamp, "postageStamp"),
        ]
        for (theme, rawValue) in expectedRawValues {
            #expect(theme.rawValue == rawValue)
            #expect(HUDTheme(rawValue: rawValue) == theme)
            let data = try JSONEncoder().encode(theme)
            let decoded = try JSONDecoder().decode(HUDTheme.self, from: data)
            #expect(decoded == theme)
        }
    }

    @Test("SwitchFeedbackMode raw values, order, and Codable round trip")
    func switchFeedbackModeRoundTrip() throws {
        #expect(SwitchFeedbackMode.allCases == [.none, .sound, .haptic, .soundAndHaptic])
        #expect(SwitchFeedbackMode.none.rawValue == "none")
        #expect(SwitchFeedbackMode.sound.rawValue == "sound")
        #expect(SwitchFeedbackMode.haptic.rawValue == "haptic")
        #expect(SwitchFeedbackMode.soundAndHaptic.rawValue == "soundAndHaptic")

        for mode in SwitchFeedbackMode.allCases {
            #expect(SwitchFeedbackMode(rawValue: mode.rawValue) == mode)
            let data = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(SwitchFeedbackMode.self, from: data)
            #expect(decoded == mode)
        }
    }

    // MARK: - Safe fallback decoding

    @Test("Default values and invalid raw values behave as boundaries")
    func defaultValuesAndInvalidRawValues() {
        #expect(MenuBarIconMode.defaultValue == .symbol)
        #expect(HUDTheme.defaultValue == .minimal)
        #expect(SwitchFeedbackMode.defaultValue == .none)

        #expect(MenuBarIconMode(rawValue: "unknown") == nil)
        #expect(HUDTheme(rawValue: "unknown") == nil)
        #expect(SwitchFeedbackMode(rawValue: "unknown") == nil)
        #expect(MenuBarIconMode(rawValue: "Symbol") == nil)
        #expect(HUDTheme(rawValue: "MINIMAL") == nil)
        #expect(SwitchFeedbackMode(rawValue: "SoundAndHaptic") == nil)

        #expect(MenuBarIconMode.decodeOrDefault(nil) == MenuBarIconMode.defaultValue)
        #expect(HUDTheme.decodeOrDefault(nil) == HUDTheme.defaultValue)
        #expect(SwitchFeedbackMode.decodeOrDefault(nil) == SwitchFeedbackMode.defaultValue)
        #expect(HUDTheme.decodeOrDefault(" mechanicalSwitcher ") == .minimal)
        #expect(SwitchFeedbackMode.decodeOrDefault(" sound ") == .none)
    }

    @Test("decodeOrDefault falls back to defaults for nil and unknown values")
    func decodeOrDefaultFallback() {
        #expect(MenuBarIconMode.decodeOrDefault(nil) == .symbol)
        #expect(MenuBarIconMode.decodeOrDefault("") == .symbol)
        #expect(MenuBarIconMode.decodeOrDefault("legacyIcon") == .symbol)
        #expect(MenuBarIconMode.decodeOrDefault("SYMBOL") == .symbol)

        #expect(HUDTheme.decodeOrDefault(nil) == .minimal)
        #expect(HUDTheme.decodeOrDefault("") == .minimal)
        #expect(HUDTheme.decodeOrDefault("retroCRT") == .minimal)
        #expect(HUDTheme.decodeOrDefault("Minimal") == .minimal)

        #expect(SwitchFeedbackMode.decodeOrDefault(nil) == .none)
        #expect(SwitchFeedbackMode.decodeOrDefault("") == .none)
        #expect(SwitchFeedbackMode.decodeOrDefault("vibrateOnly") == .none)
        #expect(SwitchFeedbackMode.decodeOrDefault("Sound") == .none)
    }

    @Test("decodeOrDefault preserves every valid raw value")
    func decodeOrDefaultValidValues() {
        for mode in MenuBarIconMode.allCases {
            #expect(MenuBarIconMode.decodeOrDefault(mode.rawValue) == mode)
        }
        for theme in HUDTheme.allCases {
            #expect(HUDTheme.decodeOrDefault(theme.rawValue) == theme)
        }
        for mode in SwitchFeedbackMode.allCases {
            #expect(SwitchFeedbackMode.decodeOrDefault(mode.rawValue) == mode)
        }
    }

    // MARK: - HUDTheme metadata

    @Test("Only notchMochiCat is notch attached")
    func themeNotchAttachment() {
        for theme in HUDTheme.allCases {
            #expect(theme.isNotchAttached == (theme == .notchMochiCat))
        }
        #expect(HUDTheme.notchMochiCat.isNotchAttached)
        #expect(HUDTheme.allCases.filter(\.isNotchAttached).count == 1)
    }

    @Test("Theme warm palette metadata matches expected theme groups")
    func themeWarmPalette() {
        let expectedWarm: Set<HUDTheme> = [
            .notchMochiCat,
            .pixelShiba,
            .mochiKeycap,
            .postageStamp,
        ]
        for theme in HUDTheme.allCases {
            #expect(theme.usesWarmPalette == expectedWarm.contains(theme))
        }
    }

    @Test("Theme display names are non-empty and unique, preserving declared order")
    func themeDisplayNames() {
        let names = HUDTheme.allCases.map(\.displayName)
        #expect(names == [
            "미니멀",
            "기계식 스위처",
            "스플릿 플랩",
            "노치 찹쌀떡 냥이",
            "픽셀 시바",
            "모찌 키캡",
            "우표 스탬프",
        ])
        #expect(Set(names).count == HUDTheme.allCases.count)
        #expect(names.allSatisfy { !$0.isEmpty })
    }

    // MARK: - HUD display policy

    @Test("Fullscreen suppresses HUD only when hiding in fullscreen is enabled")
    func fullscreenSuppression() {
        // Baseline: enabled, not fullscreen, hide-in-fullscreen on -> visible.
        #expect(HUDDisplayPolicy.shouldShow(
            hudEnabled: true,
            hideInFullscreen: true,
            isFrontmostFullscreen: false,
            isPreview: false
        ))
        // Same settings, now frontmost fullscreen -> hidden.
        #expect(!HUDDisplayPolicy.shouldShow(
            hudEnabled: true,
            hideInFullscreen: true,
            isFrontmostFullscreen: true,
            isPreview: false
        ))
        // Fullscreen but hide-in-fullscreen disabled -> visible.
        #expect(HUDDisplayPolicy.shouldShow(
            hudEnabled: true,
            hideInFullscreen: false,
            isFrontmostFullscreen: true,
            isPreview: false
        ))
        // HUD disabled always hides regular transitions.
        #expect(!HUDDisplayPolicy.shouldShow(
            hudEnabled: false,
            hideInFullscreen: false,
            isFrontmostFullscreen: false,
            isPreview: false
        ))
        #expect(!HUDDisplayPolicy.shouldShow(
            hudEnabled: false,
            hideInFullscreen: true,
            isFrontmostFullscreen: true,
            isPreview: false
        ))
    }

    @Test("Preview always bypasses HUD and fullscreen restrictions")
    func previewBypass() {
        let combinations: [(hudEnabled: Bool, hideInFullscreen: Bool, isFrontmostFullscreen: Bool)] = [
            (false, false, false),
            (false, true, true),
            (true, true, true),
            (true, true, false),
            (true, false, true),
        ]
        for combination in combinations {
            let duringTransition = HUDDisplayPolicy.shouldShow(
                hudEnabled: combination.hudEnabled,
                hideInFullscreen: combination.hideInFullscreen,
                isFrontmostFullscreen: combination.isFrontmostFullscreen,
                isPreview: false
            )
            let duringPreview = HUDDisplayPolicy.shouldShow(
                hudEnabled: combination.hudEnabled,
                hideInFullscreen: combination.hideInFullscreen,
                isFrontmostFullscreen: combination.isFrontmostFullscreen,
                isPreview: true
            )
            #expect(duringPreview)
            if !combination.hudEnabled || (combination.hideInFullscreen && combination.isFrontmostFullscreen) {
                #expect(!duringTransition)
            } else {
                #expect(duringTransition)
            }
        }

        // Explicit before/after comparison for the disabled + fullscreen case.
        #expect(!HUDDisplayPolicy.shouldShow(
            hudEnabled: false,
            hideInFullscreen: true,
            isFrontmostFullscreen: true,
            isPreview: false
        ))
        #expect(HUDDisplayPolicy.shouldShow(
            hudEnabled: false,
            hideInFullscreen: true,
            isFrontmostFullscreen: true,
            isPreview: true
        ))
    }

    @Test("HUDDisplayPolicy covers all 16 flag combinations")
    func allHUDDisplayPolicyCombinations() {
        // Literal truth table keyed by
        // (hudEnabled << 3) | (hideInFullscreen << 2) | (isFrontmostFullscreen << 1) | isPreview.
        let expectedByBitIndex: [Int: Bool] = [
            0b0000: false,
            0b0001: true,
            0b0010: false,
            0b0011: true,
            0b0100: false,
            0b0101: true,
            0b0110: false,
            0b0111: true,
            0b1000: true,
            0b1001: true,
            0b1010: true,
            0b1011: true,
            0b1100: true,
            0b1101: true,
            0b1110: false,
            0b1111: true,
        ]
        #expect(expectedByBitIndex.count == 16)

        var visited = Set<Int>()
        var previewCount = 0

        for hudEnabled in [false, true] {
            for hideInFullscreen in [false, true] {
                for isFrontmostFullscreen in [false, true] {
                    for isPreview in [false, true] {
                        let bitIndex = (hudEnabled ? 8 : 0)
                            | (hideInFullscreen ? 4 : 0)
                            | (isFrontmostFullscreen ? 2 : 0)
                            | (isPreview ? 1 : 0)
                        visited.insert(bitIndex)

                        let actual = HUDDisplayPolicy.shouldShow(
                            hudEnabled: hudEnabled,
                            hideInFullscreen: hideInFullscreen,
                            isFrontmostFullscreen: isFrontmostFullscreen,
                            isPreview: isPreview
                        )
                        #expect(
                            expectedByBitIndex[bitIndex] == actual,
                            "hudEnabled=\(hudEnabled), hideInFullscreen=\(hideInFullscreen), isFrontmostFullscreen=\(isFrontmostFullscreen), isPreview=\(isPreview)"
                        )

                        if isPreview {
                            previewCount += 1
                            #expect(actual)
                        }
                    }
                }
            }
        }

        #expect(visited.count == 16)
        #expect(previewCount == 8)

        // Explicit preview assertions for HUD disabled and fullscreen states.
        for hideInFullscreen in [false, true] {
            for isFrontmostFullscreen in [false, true] {
                #expect(HUDDisplayPolicy.shouldShow(
                    hudEnabled: false,
                    hideInFullscreen: hideInFullscreen,
                    isFrontmostFullscreen: isFrontmostFullscreen,
                    isPreview: true
                ))
                #expect(HUDDisplayPolicy.shouldShow(
                    hudEnabled: true,
                    hideInFullscreen: hideInFullscreen,
                    isFrontmostFullscreen: isFrontmostFullscreen,
                    isPreview: true
                ))
            }
        }
    }

    // MARK: - HUD language suppression

    @Test("Hold-to-lock restore notification is suppressed within the Caps Lock HUD burst")
    func suppressesRestoredLanguageDuringCapsBurst() {
        #expect(!HUDLanguageSuppressionPolicy.shouldPresentLanguageHUD(
            nowMs: 1_100,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.keylayout.ABC",
            windowMs: 260
        ))
        // Exact window boundary remains suppressed.
        #expect(!HUDLanguageSuppressionPolicy.shouldPresentLanguageHUD(
            nowMs: 1_260,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.keylayout.ABC",
            windowMs: 260
        ))
    }

    @Test("Paired Caps unlock language switch is suppressed and consumed once")
    func suppressesPairedCapsUnlockLanguageSwitch() {
        let paired = HUDLanguageSuppressionPolicy.decideLanguageHUD(
            nowMs: 1_100,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.inputmethod.Korean.2SetKorean",
            pendingPairedSwitchAtMs: 1_000,
            windowMs: 260
        )
        #expect(!paired.shouldPresent)
        #expect(paired.consumesPairedLanguageSwitch)

        // Exact window boundary still suppresses the paired notification.
        let boundary = HUDLanguageSuppressionPolicy.decideLanguageHUD(
            nowMs: 1_260,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.inputmethod.Korean.2SetKorean",
            pendingPairedSwitchAtMs: 1_000,
            windowMs: 260
        )
        #expect(!boundary.shouldPresent)
        #expect(boundary.consumesPairedLanguageSwitch)
    }

    @Test("Paired switch suppression uses pending paired timestamp instead of Caps HUD timestamp")
    func pairedSuppressionUsesPendingPairedTimestamp() {
        // Caps HUD is outside the 260ms window but the paired switch timestamp is inside it.
        let freshlyPaired = HUDLanguageSuppressionPolicy.decideLanguageHUD(
            nowMs: 1_310,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.inputmethod.Korean.2SetKorean",
            pendingPairedSwitchAtMs: 1_100,
            windowMs: 260
        )
        #expect(!freshlyPaired.shouldPresent)
        #expect(freshlyPaired.consumesPairedLanguageSwitch)

        // Reverse timestamps: Caps HUD is inside the window but the paired timestamp is outside it.
        let expiredPaired = HUDLanguageSuppressionPolicy.decideLanguageHUD(
            nowMs: 1_310,
            lastCapsHUDMs: 1_100,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.inputmethod.Korean.2SetKorean",
            pendingPairedSwitchAtMs: 1_000,
            windowMs: 260
        )
        #expect(expiredPaired.shouldPresent)
        #expect(expiredPaired.consumesPairedLanguageSwitch)
    }

    @Test("Independent language switch after paired consumption within 260ms is shown")
    func presentsIndependentLanguageSwitchAfterPairedConsumption() {
        let subsequent = HUDLanguageSuppressionPolicy.decideLanguageHUD(
            nowMs: 1_200,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.inputmethod.Korean.2SetKorean",
            newID: "com.apple.keylayout.ABC",
            pendingPairedSwitchAtMs: nil,
            windowMs: 260
        )
        #expect(subsequent.shouldPresent)
        #expect(!subsequent.consumesPairedLanguageSwitch)
    }

    @Test("Expired paired Caps unlock language switch is presented and cleared")
    func presentsExpiredPairedCapsUnlockLanguageSwitch() {
        let expired = HUDLanguageSuppressionPolicy.decideLanguageHUD(
            nowMs: 1_261,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.inputmethod.Korean.2SetKorean",
            pendingPairedSwitchAtMs: 1_000,
            windowMs: 260
        )
        #expect(expired.shouldPresent)
        #expect(expired.consumesPairedLanguageSwitch)
    }

    @Test("Independent language switch within the burst window is presented")
    func presentsDifferentSourceDuringCapsBurst() {
        #expect(HUDLanguageSuppressionPolicy.shouldPresentLanguageHUD(
            nowMs: 1_100,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.inputmethod.Korean.2SetKorean",
            windowMs: 260
        ))
    }

    @Test("Same source after the burst window or with no prior presentation is presented")
    func presentsSameSourceAfterBurstWindow() {
        #expect(HUDLanguageSuppressionPolicy.shouldPresentLanguageHUD(
            nowMs: 1_261,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.keylayout.ABC",
            windowMs: 260
        ))
        #expect(HUDLanguageSuppressionPolicy.shouldPresentLanguageHUD(
            nowMs: 1_100,
            lastCapsHUDMs: 1_000,
            lastPresentedID: nil,
            newID: "com.apple.keylayout.ABC",
            windowMs: 260
        ))
        #expect(HUDLanguageSuppressionPolicy.shouldPresentLanguageHUD(
            nowMs: 999,
            lastCapsHUDMs: 1_000,
            lastPresentedID: "com.apple.keylayout.ABC",
            newID: "com.apple.keylayout.ABC",
            windowMs: 260
        ))
    }

    // MARK: - Switch feedback flags

    @Test("SwitchFeedbackMode sound and haptic flags cover all combinations")
    func switchFeedbackFlags() {
        #expect(!SwitchFeedbackMode.none.playsSound)
        #expect(!SwitchFeedbackMode.none.triggersHaptic)

        #expect(SwitchFeedbackMode.sound.playsSound)
        #expect(!SwitchFeedbackMode.sound.triggersHaptic)

        #expect(!SwitchFeedbackMode.haptic.playsSound)
        #expect(SwitchFeedbackMode.haptic.triggersHaptic)

        #expect(SwitchFeedbackMode.soundAndHaptic.playsSound)
        #expect(SwitchFeedbackMode.soundAndHaptic.triggersHaptic)

        let playedSound = SwitchFeedbackMode.allCases.filter(\.playsSound)
        let triggeredHaptic = SwitchFeedbackMode.allCases.filter(\.triggersHaptic)
        #expect(playedSound == [.sound, .soundAndHaptic])
        #expect(triggeredHaptic == [.haptic, .soundAndHaptic])
    }
}
