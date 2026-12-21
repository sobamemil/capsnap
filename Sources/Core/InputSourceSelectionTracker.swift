/// Lightweight platform-free input source metadata used for deterministic multilingual toggling.
public struct InputSourceDescriptor: Equatable, Sendable {
    public var sourceID: String
    public var isLatin: Bool
    public var isKorean: Bool

    public init(sourceID: String, isLatin: Bool, isKorean: Bool) {
        self.sourceID = sourceID
        self.isLatin = isLatin
        self.isKorean = isKorean
    }
}

/// Tracks the user's most recently used Latin, Korean, and MRU input sources so Tier 1
/// toggles deterministically even when three or more input sources are enabled.
public struct InputSourceSelectionTracker: Equatable, Sendable {
    public private(set) var lastLatinSourceID: String?
    public private(set) var lastKoreanSourceID: String?
    public private(set) var recentSourceIDs: [String] = []

    public init() {}

    public mutating func observe(_ source: InputSourceDescriptor) {
        if source.isLatin {
            lastLatinSourceID = source.sourceID
        }
        if source.isKorean {
            lastKoreanSourceID = source.sourceID
        }
        recentSourceIDs.removeAll { $0 == source.sourceID }
        recentSourceIDs.append(source.sourceID)
        if recentSourceIDs.count > 2 {
            recentSourceIDs.removeFirst(recentSourceIDs.count - 2)
        }
    }

    public func preferredToggleTargetID(
        current: InputSourceDescriptor,
        enabled: [InputSourceDescriptor]
    ) -> String? {
        guard enabled.count >= 2 else { return nil }

        let preferredKorean = enabled.first(where: { $0.isKorean && $0.sourceID == lastKoreanSourceID })
            ?? enabled.first(where: \.isKorean)
        let preferredLatin = enabled.first(where: { $0.isLatin && $0.sourceID == lastLatinSourceID })
            ?? enabled.first(where: \.isLatin)

        if let preferredKorean, let preferredLatin {
            if current.isKorean {
                return preferredLatin.sourceID
            }
            if current.isLatin {
                return preferredKorean.sourceID
            }
            if let recentKorOrLatin = recentSourceIDs.reversed().first(where: {
                $0 == preferredKorean.sourceID || $0 == preferredLatin.sourceID
            }) {
                return recentKorOrLatin
            }
            return preferredLatin.sourceID
        }

        if let previousID = recentSourceIDs.reversed().first(where: { id in
            id != current.sourceID && enabled.contains(where: { $0.sourceID == id })
        }) {
            return previousID
        }

        if let currentIndex = enabled.firstIndex(where: { $0.sourceID == current.sourceID }) {
            return enabled[(currentIndex + 1) % enabled.count].sourceID
        }
        return enabled[0].sourceID
    }
}
