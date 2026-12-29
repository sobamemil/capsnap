import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Zero-permission fullscreen estimator based on on-screen window bounds.
@MainActor
final class FullscreenDetector {
    private struct QueryKey: Hashable {
        let screenX: Double
        let screenY: Double
        let screenWidth: Double
        let screenHeight: Double
        let visibleX: Double
        let visibleY: Double
        let visibleWidth: Double
        let visibleHeight: Double
        let primaryTopY: Double
        let frontmostPID: pid_t?
        let selfPID: pid_t
        let ownWindowFullscreen: Bool

        init(
            screenFrame: CGRect,
            screenVisibleFrame: CGRect,
            primaryTopY: CGFloat,
            frontmostPID: pid_t?,
            selfPID: pid_t,
            ownWindowFullscreen: Bool
        ) {
            screenX = Double(screenFrame.minX)
            screenY = Double(screenFrame.minY)
            screenWidth = Double(screenFrame.width)
            screenHeight = Double(screenFrame.height)
            visibleX = Double(screenVisibleFrame.minX)
            visibleY = Double(screenVisibleFrame.minY)
            visibleWidth = Double(screenVisibleFrame.width)
            visibleHeight = Double(screenVisibleFrame.height)
            self.primaryTopY = Double(primaryTopY)
            self.frontmostPID = frontmostPID
            self.selfPID = selfPID
            self.ownWindowFullscreen = ownWindowFullscreen
        }
    }

    private struct InFlightQuery {
        let id: UInt64
        let task: Task<Bool, Never>
    }

    private var inFlight: [QueryKey: InFlightQuery] = [:]
    private var nextQueryID: UInt64 = 0

    func invalidate() {
        inFlight.removeAll()
    }

    /// Coalesces concurrent queries for the same screen/process/frame into one detached evaluation.
    func evaluate(
        screenFrame: CGRect,
        screenVisibleFrame: CGRect,
        primaryTopY: CGFloat,
        frontmostPID: pid_t?,
        selfPID: pid_t,
        ownWindowFullscreen: Bool = false
    ) async -> Bool {
        let key = QueryKey(
            screenFrame: screenFrame,
            screenVisibleFrame: screenVisibleFrame,
            primaryTopY: primaryTopY,
            frontmostPID: frontmostPID,
            selfPID: selfPID,
            ownWindowFullscreen: ownWindowFullscreen
        )
        if let existing = inFlight[key] {
            return await existing.task.value
        }

        nextQueryID &+= 1
        let queryID = nextQueryID
        let task = Task.detached(priority: .utility) {
            Self.evaluate(
                screenFrame: screenFrame,
                screenVisibleFrame: screenVisibleFrame,
                primaryTopY: primaryTopY,
                frontmostPID: frontmostPID,
                selfPID: selfPID,
                ownWindowFullscreen: ownWindowFullscreen
            )
        }
        inFlight[key] = InFlightQuery(id: queryID, task: task)
        let result = await task.value
        if inFlight[key]?.id == queryID {
            inFlight.removeValue(forKey: key)
        }
        return result
    }

    /// Synchronously evaluates one screen off the transition path. Callers may dispatch this on a task.
    nonisolated static func evaluate(
        screenFrame: CGRect,
        screenVisibleFrame: CGRect,
        primaryTopY: CGFloat,
        frontmostPID: pid_t?,
        selfPID: pid_t,
        ownWindowFullscreen: Bool = false
    ) -> Bool {
        _ = frontmostPID
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        let excludedOwners: Set<String> = [
            "Window Server",
            "Dock",
            "Control Center",
            "SystemUIServer",
            "Spotlight",
            "Notification Center",
            "TextInputMenuAgent",
            "Wallpaper",
            "WallpaperImageExtension",
            "WindowManager",
            "CoreServicesUIAgent",
            "ScreenSaverEngine",
        ]

        for info in rawList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let ownerName = info[kCGWindowOwnerName as String] as? String,
                  !excludedOwners.contains(ownerName),
                  let alpha = info[kCGWindowAlpha as String] as? Double,
                  alpha > 0.01,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgBounds = CGRect(dictionaryRepresentation: boundsDict),
                  cgBounds.width > 0,
                  cgBounds.height > 0 else {
                continue
            }

            // Convert CG global top-left coordinates to AppKit bottom-left coordinates.
            let appKitBounds = CGRect(
                x: cgBounds.minX,
                y: primaryTopY - cgBounds.maxY,
                width: cgBounds.width,
                height: cgBounds.height
            )

            let overlap = appKitBounds.intersection(screenFrame)
            guard !overlap.isNull, overlap.width >= 64, overlap.height >= 64 else { continue }

            if ownerPID == selfPID {
                if ownWindowFullscreen { return true }
                return false
            }

            if let explicit = queryAXFullscreen(pid: ownerPID, matching: cgBounds) {
                return explicit
            }

            let tolerance: CGFloat = 2.0
            // With auto-hidden menu bar and Dock and no AX permission, matching windows can include non-fullscreen ones.
            let matches = abs(appKitBounds.minX - screenFrame.minX) <= tolerance
                && abs(appKitBounds.maxX - screenFrame.maxX) <= tolerance
                && abs(appKitBounds.minY - screenFrame.minY) <= tolerance
                && abs(appKitBounds.maxY - screenFrame.maxY) <= tolerance
            return matches
        }
        return false
    }

    private nonisolated static func queryAXFullscreen(pid: pid_t, matching cgBounds: CGRect) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.15)
        guard let windowsValue = axAttribute(appElement, kAXWindowsAttribute as CFString) as? [AXUIElement] else {
            return nil
        }
        let tolerance: CGFloat = 2.0
        for window in windowsValue {
            AXUIElementSetMessagingTimeout(window, 0.15)
            guard let positionValue = axAttribute(window, kAXPositionAttribute as CFString),
                  let sizeValue = axAttribute(window, kAXSizeAttribute as CFString),
                  CFGetTypeID(positionValue) == AXValueGetTypeID(),
                  CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
                continue
            }
            let positionAX = unsafeDowncast(positionValue, to: AXValue.self)
            let sizeAX = unsafeDowncast(sizeValue, to: AXValue.self)
            var origin = CGPoint.zero
            var size = CGSize.zero
            guard AXValueGetValue(positionAX, .cgPoint, &origin),
                  AXValueGetValue(sizeAX, .cgSize, &size) else {
                continue
            }
            let axBounds = CGRect(origin: origin, size: size)
            guard abs(axBounds.minX - cgBounds.minX) <= tolerance,
                  abs(axBounds.minY - cgBounds.minY) <= tolerance,
                  abs(axBounds.width - cgBounds.width) <= tolerance,
                  abs(axBounds.height - cgBounds.height) <= tolerance else {
                continue
            }
            guard let fullscreenValue = axAttribute(window, "AXFullScreen" as CFString) as? Bool else {
                return nil
            }
            return fullscreenValue
        }
        return nil
    }

    private nonisolated static func axAttribute(_ element: AXUIElement, _ attribute: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard result == .success else { return nil }
        return value
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value
    }
}
