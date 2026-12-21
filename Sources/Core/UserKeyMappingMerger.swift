/// Undo record captured when CapSnap inspects or installs its managed user key mapping.
public struct MappingUndoRecord: Equatable, Codable, Sendable {
    public var bootSessionUUID: String
    public var serviceRegistryID: UInt64
    public var managedEntry: KeyMappingEntry
    public var replacedEntries: [KeyMappingEntry]
    public var didInsert: Bool
    fileprivate var replacedRelativeOffsets: [Int]?
    fileprivate var originalInsertionIndex: Int?

    public init(
        bootSessionUUID: String,
        serviceRegistryID: UInt64,
        managedEntry: KeyMappingEntry,
        replacedEntries: [KeyMappingEntry] = [],
        didInsert: Bool = true
    ) {
        self.init(
            bootSessionUUID: bootSessionUUID,
            serviceRegistryID: serviceRegistryID,
            managedEntry: managedEntry,
            replacedEntries: replacedEntries,
            didInsert: didInsert,
            replacedRelativeOffsets: nil,
            originalInsertionIndex: nil
        )
    }

    init(
        bootSessionUUID: String,
        serviceRegistryID: UInt64,
        managedEntry: KeyMappingEntry,
        replacedEntries: [KeyMappingEntry],
        didInsert: Bool,
        replacedRelativeOffsets: [Int]?,
        originalInsertionIndex: Int? = nil
    ) {
        self.bootSessionUUID = bootSessionUUID
        self.serviceRegistryID = serviceRegistryID
        self.managedEntry = managedEntry
        self.replacedEntries = replacedEntries
        self.didInsert = didInsert
        self.replacedRelativeOffsets = replacedRelativeOffsets
        self.originalInsertionIndex = originalInsertionIndex
    }

    public static func == (lhs: MappingUndoRecord, rhs: MappingUndoRecord) -> Bool {
        lhs.bootSessionUUID == rhs.bootSessionUUID
            && lhs.serviceRegistryID == rhs.serviceRegistryID
            && lhs.managedEntry == rhs.managedEntry
            && lhs.replacedEntries == rhs.replacedEntries
            && lhs.didInsert == rhs.didInsert
    }

    /// Preserves the initial backup's `replacedEntries` and original restore position metadata
    /// when merging or updating an already-owned record in the same boot session.
    public func preservingOriginalBackup(from earlier: MappingUndoRecord) -> MappingUndoRecord {
        guard earlier.bootSessionUUID == bootSessionUUID,
              earlier.serviceRegistryID == serviceRegistryID,
              earlier.didInsert else {
            return self
        }
        return MappingUndoRecord(
            bootSessionUUID: bootSessionUUID,
            serviceRegistryID: serviceRegistryID,
            managedEntry: managedEntry,
            replacedEntries: earlier.replacedEntries,
            didInsert: true,
            replacedRelativeOffsets: earlier.replacedRelativeOffsets,
            originalInsertionIndex: earlier.originalInsertionIndex ?? originalInsertionIndex
        )
    }

    private enum CodingKeys: String, CodingKey {
        case bootSessionUUID
        case serviceRegistryID
        case managedEntry
        case replacedEntries
        case replacedEntry
        case didInsert
        case replacedRelativeOffsets
        case originalInsertionIndex
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.bootSessionUUID = try container.decode(String.self, forKey: .bootSessionUUID)
        self.serviceRegistryID = try container.decode(UInt64.self, forKey: .serviceRegistryID)
        self.managedEntry = try container.decode(KeyMappingEntry.self, forKey: .managedEntry)
        if let entries = try container.decodeIfPresent([KeyMappingEntry].self, forKey: .replacedEntries) {
            self.replacedEntries = entries
        } else if let legacySingle = try container.decodeIfPresent(KeyMappingEntry.self, forKey: .replacedEntry) {
            self.replacedEntries = [legacySingle]
        } else {
            self.replacedEntries = []
        }
        self.didInsert = try container.decodeIfPresent(Bool.self, forKey: .didInsert) ?? true
        self.replacedRelativeOffsets = try container.decodeIfPresent([Int].self, forKey: .replacedRelativeOffsets)
        self.originalInsertionIndex = try container.decodeIfPresent(Int.self, forKey: .originalInsertionIndex)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bootSessionUUID, forKey: .bootSessionUUID)
        try container.encode(serviceRegistryID, forKey: .serviceRegistryID)
        try container.encode(managedEntry, forKey: .managedEntry)
        try container.encode(replacedEntries, forKey: .replacedEntries)
        try container.encode(didInsert, forKey: .didInsert)
        try container.encodeIfPresent(replacedRelativeOffsets, forKey: .replacedRelativeOffsets)
        try container.encodeIfPresent(originalInsertionIndex, forKey: .originalInsertionIndex)
    }

    fileprivate var resolvedRelativeOffsets: [Int] {
        if let offsets = replacedRelativeOffsets, offsets.count == replacedEntries.count {
            return offsets
        }
        return Array(replacedEntries.indices)
    }
}

/// Merges and restores CapSnap's managed mapping while preserving all foreign mappings.
public enum UserKeyMappingMerger {
    /// Disposition of an automatic apply or self-healing pass on a single keyboard service.
    public enum SelfHealDisposition: Equatable, Sendable {
        case applyAllowed
        case suspendForExternalModification(conflictingEntries: [KeyMappingEntry])
    }

    public static func apply(
        existing: [KeyMappingEntry],
        managed: KeyMappingEntry,
        serviceRegistryID: UInt64,
        bootSessionUUID: String,
        previousUndo: MappingUndoRecord? = nil
    ) -> (merged: [KeyMappingEntry], undo: MappingUndoRecord) {
        // H1: When reapplying to an already-managed service in the same boot session,
        // never overwrite the initially backed-up replacedEntries or original restore position metadata.
        if let previousUndo,
           previousUndo.bootSessionUUID == bootSessionUUID,
           previousUndo.serviceRegistryID == serviceRegistryID,
           previousUndo.didInsert,
           previousUndo.managedEntry.src == managed.src {
            let liveManagedIndex = existing.firstIndex(of: previousUndo.managedEntry)
            var merged = existing.filter { $0.src != managed.src }

            let insertionIndex: Int
            if let liveManagedIndex {
                let removedBefore = existing[..<liveManagedIndex].filter { $0.src == managed.src }.count
                insertionIndex = min(max(0, liveManagedIndex - removedBefore), merged.count)
            } else if let originalIndex = previousUndo.originalInsertionIndex {
                insertionIndex = min(max(0, originalIndex), merged.count)
            } else {
                let firstMatching = existing.firstIndex { $0.src == managed.src }
                insertionIndex = min(firstMatching ?? merged.count, merged.count)
            }

            merged.insert(managed, at: insertionIndex)

            let undo = MappingUndoRecord(
                bootSessionUUID: bootSessionUUID,
                serviceRegistryID: serviceRegistryID,
                managedEntry: managed,
                replacedEntries: previousUndo.replacedEntries,
                didInsert: true,
                replacedRelativeOffsets: previousUndo.replacedRelativeOffsets,
                originalInsertionIndex: previousUndo.originalInsertionIndex ?? insertionIndex
            )
            return (merged, undo)
        }

        let matchingIndices = existing.indices.filter { existing[$0].src == managed.src }

        if matchingIndices.isEmpty {
            var merged = existing
            let insertionIndex = merged.count
            merged.append(managed)
            let undo = MappingUndoRecord(
                bootSessionUUID: bootSessionUUID,
                serviceRegistryID: serviceRegistryID,
                managedEntry: managed,
                replacedEntries: [],
                didInsert: true,
                replacedRelativeOffsets: nil,
                originalInsertionIndex: insertionIndex
            )
            return (merged, undo)
        }

        // H1: If an identical single mapping already exists, do not claim ownership.
        if matchingIndices.count == 1, existing[matchingIndices[0]] == managed {
            let undo = MappingUndoRecord(
                bootSessionUUID: bootSessionUUID,
                serviceRegistryID: serviceRegistryID,
                managedEntry: managed,
                replacedEntries: [],
                didInsert: false,
                replacedRelativeOffsets: nil,
                originalInsertionIndex: nil
            )
            return (existing, undo)
        }

        let firstIndex = matchingIndices[0]
        let replacedEntries = matchingIndices.map { existing[$0] }
        let relativeOffsets = matchingIndices.map { $0 - firstIndex }

        var merged = existing.enumerated()
            .filter { $0.element.src != managed.src }
            .map(\.element)
        let insertionIndex = min(firstIndex, merged.count)
        merged.insert(managed, at: insertionIndex)

        let undo = MappingUndoRecord(
            bootSessionUUID: bootSessionUUID,
            serviceRegistryID: serviceRegistryID,
            managedEntry: managed,
            replacedEntries: replacedEntries,
            didInsert: true,
            replacedRelativeOffsets: relativeOffsets,
            originalInsertionIndex: insertionIndex
        )
        return (merged, undo)
    }

    public static func restore(
        current: [KeyMappingEntry],
        undo: MappingUndoRecord,
        currentBootSessionUUID: String
    ) -> [KeyMappingEntry] {
        guard undo.bootSessionUUID == currentBootSessionUUID else {
            return current
        }
        guard undo.didInsert else {
            return current
        }
        guard let managedIndex = current.firstIndex(of: undo.managedEntry) else {
            return current
        }

        var restored = current
        restored.remove(at: managedIndex)
        let existingBeforeReinsert = Set(restored)

        for (entry, relOffset) in zip(undo.replacedEntries, undo.resolvedRelativeOffsets) {
            if !existingBeforeReinsert.contains(entry) {
                let targetIndex = min(max(0, managedIndex + relOffset), restored.count)
                restored.insert(entry, at: targetIndex)
            }
        }
        return restored
    }

    /// Evaluates whether automatic self-healing may apply `desiredManaged` without clobbering
    /// an external user modification (such as `Caps Lock -> F17` or `F19 -> F17`).
    public static func evaluateSelfHealDisposition(
        current: [KeyMappingEntry],
        desiredManaged: KeyMappingEntry,
        previousManaged: KeyMappingEntry? = nil,
        authorizedReplacedEntries: [KeyMappingEntry] = [],
        baselineTargetSourceMappings: Set<KeyMappingEntry> = []
    ) -> SelfHealDisposition {
        let capsEntries = current.filter { $0.src == desiredManaged.src }

        let capsIsExpectedOrEmpty: Bool
        if capsEntries.isEmpty || capsEntries == [desiredManaged] {
            capsIsExpectedOrEmpty = true
        } else if let previousManaged, capsEntries == [previousManaged] {
            capsIsExpectedOrEmpty = true
        } else if !authorizedReplacedEntries.isEmpty, capsEntries == authorizedReplacedEntries {
            capsIsExpectedOrEmpty = true
        } else {
            capsIsExpectedOrEmpty = false
        }

        var watchedTargetUsages: Set<UInt64> = [desiredManaged.dst]
        if let previousManaged {
            watchedTargetUsages.insert(previousManaged.dst)
        }

        let targetInterceptions = current.filter { entry in
            entry.src != desiredManaged.src
                && watchedTargetUsages.contains(entry.src)
                && !baselineTargetSourceMappings.contains(entry)
        }

        var conflicts: [KeyMappingEntry] = []
        if !capsIsExpectedOrEmpty {
            conflicts.append(contentsOf: capsEntries)
        }
        for entry in targetInterceptions where !conflicts.contains(entry) {
            conflicts.append(entry)
        }

        if conflicts.isEmpty {
            return .applyAllowed
        }
        return .suspendForExternalModification(conflictingEntries: conflicts)
    }
}
