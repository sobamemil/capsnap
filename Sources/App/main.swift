import AppKit
import CHIDSystem
import Darwin
import Foundation

precondition(
    CHIDSystemBridgedSymbolCount() == 6,
    "CHIDSystem failed to resolve required IOKit HID symbols"
)

let targetBundleID = Bundle.main.bundleIdentifier ?? AppConstants.bundleIdentifier
let currentPID = ProcessInfo.processInfo.processIdentifier

let existingInstances = NSRunningApplication
    .runningApplications(withBundleIdentifier: targetBundleID)
    .filter { $0.processIdentifier != currentPID && !$0.isTerminated }

if !existingInstances.isEmpty {
    DistributedNotificationCenter.default().postNotificationName(
        AppConstants.openSettingsNotification,
        object: targetBundleID,
        userInfo: nil,
        deliverImmediately: true
    )
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let delegate = AppDelegate()
app.delegate = delegate

withExtendedLifetime(delegate) {
    app.run()
}
