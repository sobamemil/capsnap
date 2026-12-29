import AppKit
import Core
import CoreGraphics
import Foundation
import IOKit

@MainActor
final class SelfHealingWatchdog {
    enum HealStage: Sendable {
        case fast300ms
        case settled2000ms
    }

    private final class WeakBox {
        weak var owner: SelfHealingWatchdog?
        init(_ owner: SelfHealingWatchdog) {
            self.owner = owner
        }
    }

    private static var nextToken: UInt = 1
    private static var registry: [UInt: WeakBox] = [:]

    private static let unlockConfirmationRetryDelaysMs: [Int64] = [150, 350, 700, 1_200]

    private let token: UInt
    private var notificationPort: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var debounceTask: Task<Void, Never>?
    private var unlockRetryTask: Task<Void, Never>?
    private var isStarted: Bool = false

    var onHealRequested: ((HealStage) -> Void)?
    var onSystemWake: (() -> Void)?
    var onScreenUnlocked: (() -> Void)?
    var onScreenLocked: (() -> Void)?
    var onApplicationActivated: (() -> Void)?

    init() {
        let assigned = Self.nextToken
        Self.nextToken &+= 1
        self.token = assigned
        Self.registry[assigned] = WeakBox(self)
    }

    // MARK: - Live CGSession Screen Lock Verification (H3: Strictly Fail-Closed)

    nonisolated static func queryIsScreenCurrentlyLocked() -> Bool {
        let dict = CGSessionCopyCurrentDictionary() as? [String: Any]
        return SessionLockEvaluator.isScreenLockedOrUnconfirmed(dict)
    }

    nonisolated static func queryIsSessionConfirmedUnlocked() -> Bool {
        let dict = CGSessionCopyCurrentDictionary() as? [String: Any]
        return SessionLockEvaluator.isSessionConfirmedUnlocked(dict)
    }

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true

        setupIOKitNotifications()
        setupWorkspaceNotifications()
        setupDistributedNotifications()
    }

    func stop() {
        cancelScheduledHeal()
        cancelUnlockRetry()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distCenter.removeObserver(observer)
        }
        distributedObservers.removeAll()

        for iterator in iterators where iterator != IO_OBJECT_NULL {
            IOObjectRelease(iterator)
        }
        iterators.removeAll()

        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }

        isStarted = false
    }

    func shutdown() {
        stop()
        Self.registry.removeValue(forKey: token)
    }

    // MARK: - Two-Stage Cancellable Debounce (0.3s + 2.0s, Zero Polling)

    func scheduleTwoStageHeal() {
        guard Self.queryIsSessionConfirmedUnlocked() else {
            cancelScheduledHeal()
            return
        }
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled,
                  let self,
                  Self.queryIsSessionConfirmedUnlocked() else { return }
            self.onHealRequested?(.fast300ms)

            try? await Task.sleep(for: .milliseconds(1700))
            guard !Task.isCancelled,
                  Self.queryIsSessionConfirmedUnlocked() else { return }
            self.onHealRequested?(.settled2000ms)
        }
    }

    func cancelScheduledHeal() {
        debounceTask?.cancel()
        debounceTask = nil
    }

    private func cancelUnlockRetry() {
        unlockRetryTask?.cancel()
        unlockRetryTask = nil
    }

    /// Handles `screenIsUnlocked` / `sessionDidBecomeActive` while accounting for the macOS race
    /// where `CGSessionCopyCurrentDictionary()` transiently still reports locked for a few hundred ms.
    /// Remains strictly fail-closed: only emits `onScreenUnlocked` after `queryIsSessionConfirmedUnlocked()` returns `true`.
    private func handlePotentialUnlockNotification() {
        cancelUnlockRetry()
        if Self.queryIsSessionConfirmedUnlocked() {
            onScreenUnlocked?()
            scheduleTwoStageHeal()
            return
        }

        cancelScheduledHeal()
        unlockRetryTask = Task { @MainActor [weak self] in
            for delayMs in Self.unlockConfirmationRetryDelaysMs {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled, let self else { return }
                if Self.queryIsSessionConfirmedUnlocked() {
                    self.unlockRetryTask = nil
                    self.onScreenUnlocked?()
                    self.scheduleTwoStageHeal()
                    return
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.unlockRetryTask = nil
            self.onScreenLocked?()
        }
    }

    // MARK: - IOKit Matching Notifications

    private func setupIOKitNotifications() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        notificationPort = port

        registerMatchingNotification(
            port: port,
            notificationType: kIOFirstMatchNotification,
            serviceClassName: "IOHIDDevice"
        )
        registerMatchingNotification(
            port: port,
            notificationType: kIOFirstMatchNotification,
            serviceClassName: "IOHIDEventService"
        )
        registerMatchingNotification(
            port: port,
            notificationType: kIOTerminatedNotification,
            serviceClassName: "IOHIDEventService"
        )
    }

    private func registerMatchingNotification(
        port: IONotificationPortRef,
        notificationType: String,
        serviceClassName: String
    ) {
        guard let matching = IOServiceMatching(serviceClassName) else { return }
        var iterator: io_iterator_t = IO_OBJECT_NULL
        let refCon = UnsafeMutableRawPointer(bitPattern: token)

        let kr = IOServiceAddMatchingNotification(
            port,
            notificationType,
            matching,
            Self.ioServiceMatchingCallback,
            refCon,
            &iterator
        )

        guard kr == KERN_SUCCESS, iterator != IO_OBJECT_NULL else {
            if iterator != IO_OBJECT_NULL {
                IOObjectRelease(iterator)
            }
            return
        }

        // Mandatory initial drain to arm IOKit notifications.
        Self.drainIterator(iterator)
        iterators.append(iterator)
    }

    nonisolated private static func drainIterator(_ iterator: io_iterator_t) {
        guard iterator != IO_OBJECT_NULL else { return }
        while true {
            let service = IOIteratorNext(iterator)
            if service == IO_OBJECT_NULL { break }
            IOObjectRelease(service)
        }
    }

    private static let ioServiceMatchingCallback: IOServiceMatchingCallback = { refCon, iterator in
        SelfHealingWatchdog.drainIterator(iterator)
        let token = UInt(bitPattern: refCon)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                SelfHealingWatchdog.registry[token]?.owner?.scheduleTwoStageHeal()
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    SelfHealingWatchdog.registry[token]?.owner?.scheduleTwoStageHeal()
                }
            }
        }
    }

    // MARK: - NSWorkspace & Screen Lock Notifications

    private func setupWorkspaceNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        let token = self.token

        // H3: didWake MUST only emit onSystemWake; never treat wake as screen unlock.
        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard let owner = Self.registry[token]?.owner else { return }
                    owner.onSystemWake?()
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard let owner = Self.registry[token]?.owner else { return }
                    owner.cancelScheduledHeal()
                    owner.cancelUnlockRetry()
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.sessionDidResignActiveNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard let owner = Self.registry[token]?.owner else { return }
                    owner.cancelScheduledHeal()
                    owner.cancelUnlockRetry()
                    owner.onScreenLocked?()
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.sessionDidBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard let owner = Self.registry[token]?.owner else { return }
                    owner.handlePotentialUnlockNotification()
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    Self.registry[token]?.owner?.onApplicationActivated?()
                }
            }
        )
    }

    private func setupDistributedNotifications() {
        let center = DistributedNotificationCenter.default()
        let token = self.token

        distributedObservers.append(
            center.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard let owner = Self.registry[token]?.owner else { return }
                    owner.cancelScheduledHeal()
                    owner.cancelUnlockRetry()
                    owner.onScreenLocked?()
                }
            }
        )

        distributedObservers.append(
            center.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    guard let owner = Self.registry[token]?.owner else { return }
                    owner.handlePotentialUnlockNotification()
                }
            }
        )
    }
}
