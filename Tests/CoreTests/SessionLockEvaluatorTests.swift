import Foundation
import Testing
import Core

@Suite("SessionLockEvaluator")
struct SessionLockEvaluatorTests {
    @Test("H3: nil or empty session dictionary fails closed as locked")
    func nilOrEmptyDictionaryFailsClosed() {
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(nil) == false)
        #expect(SessionLockEvaluator.isScreenLockedOrUnconfirmed(nil) == true)
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked([:]) == false)
        #expect(SessionLockEvaluator.isScreenLockedOrUnconfirmed([:]) == true)
    }

    @Test("H3: Unparseable or off-console or locked session keys fail closed as locked")
    func unparseableOrLockedKeysFailClosed() {
        let lockedSession: [String: Any] = [
            SessionLockEvaluator.onConsoleKey: NSNumber(value: true),
            SessionLockEvaluator.loginDoneKey: NSNumber(value: true),
            SessionLockEvaluator.screenIsLockedKey: NSNumber(value: true),
        ]
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(lockedSession) == false)
        #expect(SessionLockEvaluator.isScreenLockedOrUnconfirmed(lockedSession) == true)

        let offConsoleSession: [String: Any] = [
            SessionLockEvaluator.onConsoleKey: NSNumber(value: false),
            SessionLockEvaluator.loginDoneKey: NSNumber(value: true),
        ]
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(offConsoleSession) == false)

        let unparseableLockValue: [String: Any] = [
            SessionLockEvaluator.onConsoleKey: NSNumber(value: true),
            SessionLockEvaluator.screenIsLockedKey: ["unexpected": 1],
        ]
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(unparseableLockValue) == false)

        let unparseableConsoleValue: [String: Any] = [
            SessionLockEvaluator.onConsoleKey: "unknown",
        ]
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(unparseableConsoleValue) == false)
    }

    @Test("H3: Active on-console session with absent or false lock key confirms unlocked")
    func activeUnlockedConsoleSession() {
        let standardUnlocked: [String: Any] = [
            SessionLockEvaluator.onConsoleKey: NSNumber(value: 1),
            SessionLockEvaluator.loginDoneKey: NSNumber(value: 1),
        ]
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(standardUnlocked) == true)
        #expect(SessionLockEvaluator.isScreenLockedOrUnconfirmed(standardUnlocked) == false)

        let explicitFalseLock: [String: Any] = [
            SessionLockEvaluator.onConsoleKey: true,
            SessionLockEvaluator.loginDoneKey: true,
            SessionLockEvaluator.screenIsLockedKey: NSNumber(value: 0),
        ]
        #expect(SessionLockEvaluator.isSessionConfirmedUnlocked(explicitFalseLock) == true)
        #expect(SessionLockEvaluator.isScreenLockedOrUnconfirmed(explicitFalseLock) == false)
    }
}
