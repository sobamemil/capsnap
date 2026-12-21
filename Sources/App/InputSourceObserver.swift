import Carbon.HIToolbox
import Core
import CoreFoundation
import Foundation

@MainActor
final class InputSourceObserver {
    struct Snapshot: Equatable, Sendable {
        var sourceID: String
        var localizedName: String
        var isLatin: Bool
        var isKorean: Bool
        var shortBadge: String

        var descriptor: InputSourceDescriptor {
            InputSourceDescriptor(
                sourceID: sourceID,
                isLatin: isLatin,
                isKorean: isKorean
            )
        }
    }

    private final class WeakBox {
        weak var owner: InputSourceObserver?
        init(_ owner: InputSourceObserver) {
            self.owner = owner
        }
    }

    private static var nextToken: UInt = 1
    private static var registry: [UInt: WeakBox] = [:]

    private let token: UInt
    private var isObserving: Bool = false
    private(set) var selectionTracker = InputSourceSelectionTracker()

    private(set) var latestSnapshot: Snapshot = Snapshot(
        sourceID: "com.apple.keylayout.ABC",
        localizedName: "ABC",
        isLatin: true,
        isKorean: false,
        shortBadge: "EN"
    )
    private(set) var latestEnabledCount: Int = 2

    var onSelectedSourceChanged: ((Snapshot) -> Void)?
    var onEnabledSourcesChanged: ((Int) -> Void)?

    init() {
        let assigned = Self.nextToken
        Self.nextToken &+= 1
        self.token = assigned
        Self.registry[assigned] = WeakBox(self)
    }

    // MARK: - Observation Lifecycle

    func startObserving() {
        guard !isObserving else { return }
        guard let center = CFNotificationCenterGetDistributedCenter() else { return }

        let observerPtr = UnsafeRawPointer(bitPattern: token)
        CFNotificationCenterAddObserver(
            center,
            observerPtr,
            Self.distributedNotificationCallback,
            kTISNotifySelectedKeyboardInputSourceChanged,
            nil,
            .deliverImmediately
        )
        CFNotificationCenterAddObserver(
            center,
            observerPtr,
            Self.distributedNotificationCallback,
            kTISNotifyEnabledKeyboardInputSourcesChanged,
            nil,
            .deliverImmediately
        )
        isObserving = true
        _ = refresh()
    }

    func stopObserving() {
        if isObserving, let center = CFNotificationCenterGetDistributedCenter() {
            let observerPtr = UnsafeRawPointer(bitPattern: token)
            CFNotificationCenterRemoveEveryObserver(center, observerPtr)
        }
        isObserving = false
    }

    func shutdown() {
        stopObserving()
        Self.registry.removeValue(forKey: token)
    }

    // MARK: - Queries

    @discardableResult
    func refresh() -> (current: Snapshot, enabledCount: Int) {
        let current = queryCurrentSnapshot()
        let count = max(1, copyEnabledSelectableKeyboardSources().count)
        latestSnapshot = current
        latestEnabledCount = count
        selectionTracker.observe(current.descriptor)
        return (current, count)
    }

    func queryCurrentSnapshot() -> Snapshot {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return latestSnapshot
        }
        return makeSnapshot(from: source)
    }

    func enabledInputSourceSnapshots() -> [Snapshot] {
        copyEnabledSelectableKeyboardSources().map { makeSnapshot(from: $0) }
    }

    // MARK: - Programmatic Input Source Selection (H5 & M8)

    /// Directly selects the enabled input source matching `sourceID`, verifying `TISSelectInputSource` succeeded.
    @discardableResult
    func selectInputSource(id sourceID: String) -> Bool {
        let sources = copyEnabledSelectableKeyboardSources()
        guard !sources.isEmpty else { return false }

        for source in sources {
            let snapshot = makeSnapshot(from: source)
            if snapshot.sourceID == sourceID {
                let status = TISSelectInputSource(source)
                guard status == noErr else {
                    return false
                }
                latestSnapshot = snapshot
                selectionTracker.observe(snapshot.descriptor)
                return true
            }
        }
        return false
    }

    /// Deterministically toggles between the user's preferred Korean/Latin pair (or MRU pair when 3+ non-Korean sources exist).
    @discardableResult
    func selectPreferredToggleInputSource() -> Bool {
        let sources = copyEnabledSelectableKeyboardSources()
        guard sources.count >= 2 else { return false }

        let current = queryCurrentSnapshot()
        selectionTracker.observe(current.descriptor)

        let snapshots = sources.map { makeSnapshot(from: $0) }
        let descriptors = snapshots.map(\.descriptor)

        guard let targetID = selectionTracker.preferredToggleTargetID(
            current: current.descriptor,
            enabled: descriptors
        ),
        let targetIndex = snapshots.firstIndex(where: { $0.sourceID == targetID }) else {
            return false
        }

        let status = TISSelectInputSource(sources[targetIndex])
        guard status == noErr else {
            return false
        }
        let chosen = snapshots[targetIndex]
        latestSnapshot = chosen
        selectionTracker.observe(chosen.descriptor)
        return true
    }

    @discardableResult
    func selectNextInputSource() -> Bool {
        selectPreferredToggleInputSource()
    }

    // MARK: - Private TIS Helpers (Strictly @MainActor)

    private func copyEnabledSelectableKeyboardSources() -> [TISInputSource] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: kCFBooleanTrue as Any,
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue as Any,
        ]
        guard let cfArray = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() else {
            return []
        }
        let count = CFArrayGetCount(cfArray)
        var results: [TISInputSource] = []
        results.reserveCapacity(count)
        for index in 0..<count {
            guard let ptr = CFArrayGetValueAtIndex(cfArray, index) else { continue }
            let source = Unmanaged<TISInputSource>.fromOpaque(ptr).takeUnretainedValue()
            results.append(source)
        }
        return results
    }

    private func makeSnapshot(from source: TISInputSource) -> Snapshot {
        let sourceID = readStringProperty(source, key: kTISPropertyInputSourceID) ?? "unknown"
        let localizedName = readStringProperty(source, key: kTISPropertyLocalizedName) ?? sourceID
        let asciiCapable = readBoolProperty(source, key: kTISPropertyInputSourceIsASCIICapable) ?? false
        let languages = readStringArrayProperty(source, key: kTISPropertyInputSourceLanguages)
        let primaryLang = languages.first?.lowercased() ?? ""
        let lowerID = sourceID.lowercased()

        let isKorean = primaryLang.hasPrefix("ko")
            || lowerID.contains("korean")
            || lowerID.contains("hangul")
            || lowerID.contains("gureum")

        let isNonLatinCJK = isKorean
            || primaryLang.hasPrefix("ja")
            || primaryLang.hasPrefix("zh")
            || lowerID.contains("japanese")
            || lowerID.contains("kotoeri")
            || lowerID.contains("scim")
            || lowerID.contains("tcim")

        let isLatin = asciiCapable && !isNonLatinCJK

        let badge: String
        if isKorean {
            badge = "한"
        } else if isLatin {
            badge = "EN"
        } else if primaryLang.hasPrefix("ja") {
            badge = "あ"
        } else if primaryLang.hasPrefix("zh") {
            badge = "中"
        } else {
            let trimmed = localizedName.trimmingCharacters(in: .whitespacesAndNewlines)
            badge = trimmed.isEmpty ? "EN" : String(trimmed.prefix(2)).uppercased()
        }

        return Snapshot(
            sourceID: sourceID,
            localizedName: localizedName,
            isLatin: isLatin,
            isKorean: isKorean,
            shortBadge: badge
        )
    }

    private func readStringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue() as String
    }

    private func readBoolProperty(_ source: TISInputSource, key: CFString) -> Bool? {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else { return nil }
        let cfBool = Unmanaged<CFBoolean>.fromOpaque(rawPtr).takeUnretainedValue()
        return CFBooleanGetValue(cfBool)
    }

    private func readStringArrayProperty(_ source: TISInputSource, key: CFString) -> [String] {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else { return [] }
        let cfArray = Unmanaged<CFArray>.fromOpaque(rawPtr).takeUnretainedValue()
        return (cfArray as? [String]) ?? []
    }

    private func handleNotification(named notificationName: String) {
        if notificationName == (kTISNotifySelectedKeyboardInputSourceChanged as String) {
            let snapshot = queryCurrentSnapshot()
            latestSnapshot = snapshot
            selectionTracker.observe(snapshot.descriptor)
            onSelectedSourceChanged?(snapshot)
        } else if notificationName == (kTISNotifyEnabledKeyboardInputSourcesChanged as String) {
            let (_, count) = refresh()
            onEnabledSourcesChanged?(count)
        }
    }

    private static let distributedNotificationCallback: CFNotificationCallback = { _, observer, name, _, _ in
        let token = UInt(bitPattern: observer)
        let rawName = (name?.rawValue as String?) ?? ""
        Task { @MainActor in
            InputSourceObserver.registry[token]?.owner?.handleNotification(named: rawName)
        }
    }
}
