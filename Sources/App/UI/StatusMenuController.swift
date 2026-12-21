import AppKit
import Core
import Observation
import SwiftUI

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate, NSWindowDelegate {
    private final class ContentSizingHostingController<Content: View>: NSHostingController<Content> {
        var onPreferredContentSizeChange: ((NSSize) -> Void)?

        override var preferredContentSize: NSSize {
            didSet {
                guard oldValue != preferredContentSize else { return }
                onPreferredContentSizeChange?(preferredContentSize)
            }
        }
    }

    private let coordinator: EngineCoordinator
    private let preferences: PreferencesStore
    private let statusItem: NSStatusItem
    private let menu: NSMenu

    private var settingsWindow: NSWindow?
    private var wizardWindow: NSWindow?
    private var savedFrontmostApp: NSRunningApplication?

    init(
        coordinator: EngineCoordinator = .shared,
        preferences: PreferencesStore = .shared
    ) {
        self.coordinator = coordinator
        self.preferences = preferences
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.menu = NSMenu()
        super.init()

        self.menu.delegate = self
        self.statusItem.menu = self.menu

        updateStatusBarAppearance()
        observeCoordinatorState()
    }

    func teardown() {
        settingsWindow?.delegate = nil
        settingsWindow?.contentViewController = nil
        settingsWindow?.close()
        settingsWindow = nil

        wizardWindow?.delegate = nil
        wizardWindow?.contentViewController = nil
        wizardWindow?.close()
        wizardWindow = nil

        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Reactive Status Item Rendering (Zero Polling)

    private func observeCoordinatorState() {
        withObservationTracking {
            _ = coordinator.currentBadgeText
            _ = coordinator.currentSourceName
            _ = coordinator.isCapsLockEngaged
            _ = coordinator.isPaused
            _ = coordinator.conflicts
            _ = coordinator.activeTargetKey
            _ = coordinator.currentResolution
            _ = coordinator.mappedKeyboardCount
            _ = coordinator.failedKeyboardCount
            _ = coordinator.engineApplyError
            _ = coordinator.lastHardwareError
            _ = coordinator.lastInputSourceError
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateStatusBarAppearance()
                self.observeCoordinatorState()
            }
        }
    }

    private var hasProblemForMenuBar: Bool {
        coordinator.hasBlockerConflict
            || coordinator.hasEngineFailure
            || coordinator.hasWarningConflict
            || coordinator.hasKeyboardWarning
    }

    private func updateStatusBarAppearance() {
        guard let button = statusItem.button else { return }

        let badge = coordinator.currentBadgeText
        let capsOn = coordinator.isCapsLockEngaged
        let hasAlertSymbol = coordinator.hasBlockerConflict || coordinator.hasEngineFailure
        let isPaused = coordinator.isPaused

        button.title = ""
        button.image = Self.renderStatusBadgeImage(
            text: badge,
            capsLockOn: capsOn,
            showAlertSymbol: hasAlertSymbol,
            isPaused: isPaused
        )
        button.imagePosition = .imageOnly

        if coordinator.isPaused {
            button.toolTip = "CapSnap · 일시 중지됨"
        } else if hasProblemForMenuBar {
            button.toolTip = "CapSnap · 확인 필요"
        } else {
            button.toolTip = "CapSnap · \(coordinator.currentSourceName)"
        }
    }

    /// Thread defense: eagerly rasterizes 1x and 2x static `NSBitmapImageRep` representations
    /// on `@MainActor` so AppKit never invokes a lazy `drawingHandler` closure off the main thread.
    private static func renderStatusBadgeImage(
        text: String,
        capsLockOn: Bool,
        showAlertSymbol: Bool,
        isPaused: Bool
    ) -> NSImage {
        let displayText: String
        if text == "EN" {
            displayText = "A"
        } else {
            displayText = String(text.prefix(2))
        }

        let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        let textColor = NSColor.black.withAlphaComponent(isPaused ? 0.42 : 1.0)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
        ]
        let textSize = (displayText as NSString).size(withAttributes: attrs)

        let symbolName: String?
        if showAlertSymbol {
            symbolName = "exclamationmark.triangle"
        } else if capsLockOn {
            symbolName = "capslock"
        } else {
            symbolName = nil
        }

        let symbolImage: NSImage? = symbolName.flatMap { name in
            guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
                return nil
            }
            let palette = NSImage.SymbolConfiguration(paletteColors: [textColor])
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium).applying(palette)
            return base.withSymbolConfiguration(config)
        }

        let symbolSize = symbolImage?.size ?? .zero
        let symbolGap: CGFloat = symbolImage == nil ? 0 : 2
        let sidePadding: CGFloat = 4
        let imageHeight: CGFloat = 18
        let contentWidth = textSize.width + symbolGap + symbolSize.width
        let imageWidth = ceil(contentWidth) + sidePadding * 2
        let logicalSize = NSSize(width: imageWidth, height: imageHeight)

        let image = NSImage(size: logicalSize)

        for scaleFactor in [1, 2] {
            let pixelsWide = max(1, Int((imageWidth * CGFloat(scaleFactor)).rounded()))
            let pixelsHigh = max(1, Int((imageHeight * CGFloat(scaleFactor)).rounded()))

            guard let bitmapRep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelsWide,
                pixelsHigh: pixelsHigh,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else {
                continue
            }
            bitmapRep.size = logicalSize

            NSGraphicsContext.saveGraphicsState()
            if let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmapRep) {
                NSGraphicsContext.current = graphicsContext
                let ctx = graphicsContext.cgContext
                ctx.saveGState()
                ctx.setShouldAntialias(true)

                let textOrigin = NSPoint(
                    x: sidePadding,
                    y: (imageHeight - textSize.height) / 2
                )
                (displayText as NSString).draw(at: textOrigin, withAttributes: attrs)

                if let symbolImage {
                    let symbolRect = NSRect(
                        x: sidePadding + textSize.width + symbolGap,
                        y: round((imageHeight - symbolSize.height) / 2),
                        width: symbolSize.width,
                        height: symbolSize.height
                    )
                    symbolImage.draw(
                        in: symbolRect,
                        from: .zero,
                        operation: .sourceOver,
                        fraction: 1.0
                    )
                }

                ctx.restoreGState()
                graphicsContext.flushGraphics()
            }
            NSGraphicsContext.restoreGraphicsState()

            image.addRepresentation(bitmapRep)
        }

        image.isTemplate = true
        return image
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let headline: String
        if coordinator.isPaused {
            headline = "한영 전환 일시 중지됨 · \(coordinator.currentSourceName)"
        } else {
            headline = "한영 전환 켜짐 · \(coordinator.currentSourceName)"
        }
        let headerItem = NSMenuItem(title: headline, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let hasProblem = !coordinator.isPaused
            && (!coordinator.conflicts.isEmpty || coordinator.hasEngineFailure || coordinator.hasKeyboardWarning)
        if hasProblem {
            let problemItem = NSMenuItem(
                title: "확인이 필요해요",
                action: #selector(handleOpenSettings),
                keyEquivalent: ""
            )
            problemItem.target = self
            menu.addItem(problemItem)
        }

        menu.addItem(.separator())

        let pauseTitle = coordinator.isPaused ? "한영 전환 다시 켜기" : "한영 전환 일시 중지"
        let pauseItem = NSMenuItem(
            title: pauseTitle,
            action: #selector(handleTogglePause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        let needsRecovery = coordinator.isCapsLockEngaged
            || coordinator.hasEngineFailure
            || coordinator.isResolutionUnavailable
            || coordinator.hasWarningConflict
            || coordinator.hasKeyboardWarning
        let recoverTitle = needsRecovery ? "대문자 잠금 해제" : "다시 적용"
        let recoverItem = NSMenuItem(
            title: recoverTitle,
            action: #selector(handleRecoverNow),
            keyEquivalent: ""
        )
        recoverItem.target = self
        menu.addItem(recoverItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "설정...",
            action: #selector(handleOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(
            title: "CapSnap 종료",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func handleRecoverNow() {
        coordinator.unstickCapsLockNow()
    }

    @objc private func handleTogglePause() {
        coordinator.togglePause()
    }

    @objc private func handleOpenSettings() {
        openSettingsWindow()
    }

    @objc private func handleQuit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - On-Demand SwiftUI Window Lifecycle & Focus Restoration

    func openSettingsWindow() {
        capturePreviousFrontmostAppIfNeeded()
        coordinator.refreshConflicts()
        coordinator.refreshLaunchAtLoginStatus()

        if let existing = settingsWindow {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            coordinator: coordinator,
            preferences: preferences,
            onOpenWizard: { [weak self] in
                self?.openWizardWindow()
            }
        )
        let hostingController = ContentSizingHostingController(rootView: rootView)
        hostingController.sizingOptions = [.preferredContentSize]

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "CapSnap"
        window.titlebarAppearsTransparent = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.delegate = self

        hostingController.onPreferredContentSizeChange = { [weak window] size in
            guard let window else { return }
            Self.resizeWindow(window, toContentSize: size, maxHeight: 560)
        }

        self.settingsWindow = window
        window.layoutIfNeeded()
        Self.resizeWindow(window, toContentSize: hostingController.preferredContentSize, maxHeight: 560)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func openWizardWindow() {
        capturePreviousFrontmostAppIfNeeded()
        coordinator.refreshConflicts()
        coordinator.refreshLaunchAtLoginStatus()

        if let existing = wizardWindow {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SetupWizardView(
            coordinator: coordinator,
            preferences: preferences,
            onFinish: { [weak self] in
                self?.wizardWindow?.close()
            }
        )
        let hostingController = ContentSizingHostingController(rootView: rootView)
        hostingController.sizingOptions = [.preferredContentSize]

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 290),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "CapSnap 시작하기"
        window.titlebarAppearsTransparent = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.delegate = self

        hostingController.onPreferredContentSizeChange = { [weak window] size in
            guard let window else { return }
            Self.resizeWindow(window, toContentSize: size, maxHeight: 560)
        }

        self.wizardWindow = window
        window.layoutIfNeeded()
        Self.resizeWindow(window, toContentSize: hostingController.preferredContentSize, maxHeight: 560)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private static func resizeWindow(_ window: NSWindow, toContentSize size: NSSize, maxHeight: CGFloat) {
        guard size.width > 0, size.height > 0 else { return }
        let targetSize = NSSize(width: size.width, height: min(size.height, maxHeight))
        let currentSize = window.contentRect(forFrameRect: window.frame).size
        guard abs(currentSize.width - targetSize.width) > 0.5
            || abs(currentSize.height - targetSize.height) > 0.5 else { return }

        if window.isVisible {
            let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            window.setContentSize(targetSize)
            var frame = window.frame
            frame.origin.x = topLeft.x
            frame.origin.y = topLeft.y - frame.height
            window.setFrame(frame, display: true)
        } else {
            window.setContentSize(targetSize)
        }
    }

    private func capturePreviousFrontmostAppIfNeeded() {
        guard settingsWindow == nil && wizardWindow == nil else { return }
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            savedFrontmostApp = frontmost
        }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }

        if closingWindow === settingsWindow {
            closingWindow.delegate = nil
            closingWindow.contentViewController = nil
            settingsWindow = nil
        } else if closingWindow === wizardWindow {
            closingWindow.delegate = nil
            closingWindow.contentViewController = nil
            wizardWindow = nil
        }

        if settingsWindow == nil && wizardWindow == nil {
            if let previousApp = savedFrontmostApp, !previousApp.isTerminated {
                NSApp.yieldActivation(to: previousApp)
                previousApp.activate()
            }
            savedFrontmostApp = nil
        }
    }
}
