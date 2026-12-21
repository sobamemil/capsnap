import Testing
import Core

@Suite("InputSourceSelectionTracker")
struct InputSourceSelectionTrackerTests {
    private let abc = InputSourceDescriptor(
        sourceID: "com.apple.keylayout.ABC",
        isLatin: true,
        isKorean: false
    )
    private let dvorak = InputSourceDescriptor(
        sourceID: "com.apple.keylayout.Dvorak",
        isLatin: true,
        isKorean: false
    )
    private let korean2Set = InputSourceDescriptor(
        sourceID: "com.apple.inputmethod.Korean.2SetKorean",
        isLatin: false,
        isKorean: true
    )
    private let korean3Set = InputSourceDescriptor(
        sourceID: "com.apple.inputmethod.Korean.3SetKorean",
        isLatin: false,
        isKorean: true
    )
    private let japanese = InputSourceDescriptor(
        sourceID: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese",
        isLatin: false,
        isKorean: false
    )
    private let chinese = InputSourceDescriptor(
        sourceID: "com.apple.inputmethod.SCIM.ITABC",
        isLatin: false,
        isKorean: false
    )

    @Test("H5: Three-language setup toggles strictly between last used Korean and Latin without drifting into Japanese")
    func threeLanguagesKoreanLatinToggle() {
        let enabled = [abc, korean2Set, japanese]
        var tracker = InputSourceSelectionTracker()
        tracker.observe(abc)
        tracker.observe(korean2Set)

        // Rapid toggling Korean <-> English never drifts into Japanese.
        #expect(tracker.preferredToggleTargetID(current: korean2Set, enabled: enabled) == abc.sourceID)
        tracker.observe(abc)
        #expect(tracker.preferredToggleTargetID(current: abc, enabled: enabled) == korean2Set.sourceID)
        tracker.observe(korean2Set)

        // When user switches manually to Japanese, next Caps Lock press returns to most recent Korean/Latin (Korean).
        tracker.observe(japanese)
        #expect(tracker.preferredToggleTargetID(current: japanese, enabled: enabled) == korean2Set.sourceID)
    }

    @Test("H5: Tracks most recently used Latin and Korean variants among 4+ enabled input sources")
    func remembersLastUsedLatinAndKoreanVariants() {
        let enabled = [abc, dvorak, korean2Set, korean3Set, japanese]
        var tracker = InputSourceSelectionTracker()

        tracker.observe(dvorak)
        tracker.observe(korean3Set)

        #expect(tracker.preferredToggleTargetID(current: korean3Set, enabled: enabled) == dvorak.sourceID)
        #expect(tracker.preferredToggleTargetID(current: dvorak, enabled: enabled) == korean3Set.sourceID)
    }

    @Test("H5: Non-Korean multilingual setup toggles between the two most recently used sources")
    func nonKoreanMultilingualMRUToggle() {
        let enabled = [abc, japanese, chinese]
        var tracker = InputSourceSelectionTracker()

        tracker.observe(abc)
        tracker.observe(japanese)

        #expect(tracker.preferredToggleTargetID(current: japanese, enabled: enabled) == abc.sourceID)
        tracker.observe(abc)
        #expect(tracker.preferredToggleTargetID(current: abc, enabled: enabled) == japanese.sourceID)
    }
}
