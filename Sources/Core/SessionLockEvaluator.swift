import Foundation

/// Fail-closed evaluator for `CGSessionCopyCurrentDictionary()` screen-lock and console state.
public enum SessionLockEvaluator {
    public static let screenIsLockedKey = "CGSSessionScreenIsLocked"
    public static let onConsoleKey = "kCGSSessionOnConsoleKey"
    public static let loginDoneKey = "kCGSessionLoginDoneKey"

    /// Returns `true` ONLY when `sessionDictionary` is non-nil and explicitly confirms an active,
    /// unlocked console GUI session. Any `nil` dictionary or missing/unparseable key fails closed (`false`).
    public static func isSessionConfirmedUnlocked(_ sessionDictionary: [String: Any]?) -> Bool {
        guard let dict = sessionDictionary else {
            return false
        }

        // Must explicitly confirm the session is currently on the physical/active console.
        guard let rawOnConsole = dict[onConsoleKey],
              let onConsole = parseBool(rawOnConsole),
              onConsole else {
            return false
        }

        // If login-done metadata is present, it must parse cleanly to `true`.
        if let rawLoginDone = dict[loginDoneKey] {
            guard let loginDone = parseBool(rawLoginDone), loginDone else {
                return false
            }
        }

        // macOS omits `CGSSessionScreenIsLocked` when unlocked and sets it to `1` while locked.
        // If the key is present, it must parse cleanly to `false`; unparseable values fail closed.
        if let rawLocked = dict[screenIsLockedKey] {
            guard let isLocked = parseBool(rawLocked), !isLocked else {
                return false
            }
        }

        return true
    }

    /// Fail-closed lock check: treats `nil` or unparseable session dictionaries as locked (`true`).
    public static func isScreenLockedOrUnconfirmed(_ sessionDictionary: [String: Any]?) -> Bool {
        !isSessionConfirmedUnlocked(sessionDictionary)
    }

    private static func parseBool(_ rawValue: Any) -> Bool? {
        if let boolValue = rawValue as? Bool {
            return boolValue
        }
        if let numberValue = rawValue as? NSNumber {
            return numberValue.boolValue
        }
        if let stringValue = rawValue as? String {
            switch stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes":
                return true
            case "0", "false", "no":
                return false
            default:
                return nil
            }
        }
        return nil
    }
}
