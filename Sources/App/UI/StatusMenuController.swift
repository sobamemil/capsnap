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
            _ = preferences.menuBarIconMode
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

    private var showsProblem: Bool {
        !coordinator.isPaused && hasProblemForMenuBar
    }

    private func updateStatusBarAppearance() {
        let mode = preferences.menuBarIconMode
        guard mode != .hidden else {
            statusItem.isVisible = false
            return
        }
        statusItem.isVisible = true
        guard let button = statusItem.button else { return }

        let capsOn = coordinator.isCapsLockEngaged
        let showAlert = showsProblem
        let isPaused = coordinator.isPaused

        button.title = ""
        button.imagePosition = .imageOnly
        button.image = Self.renderStatusIcon(
            mode: mode,
            badge: coordinator.currentBadgeText,
            capsLockOn: capsOn,
            showAlertSymbol: showAlert
        )
        button.alphaValue = isPaused ? 0.42 : 1.0

        var label: String
        if isPaused {
            label = "CapSnap · 일시 중지됨"
        } else if showAlert {
            label = "CapSnap · 확인 필요"
        } else {
            label = "CapSnap · \(coordinator.currentSourceName)"
        }
        if capsOn {
            label += " · 대문자 잠금"
        }
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    /// Thread defense: eagerly rasterizes 1x and 2x static `NSBitmapImageRep` representations
    /// on `@MainActor` so AppKit never invokes a lazy `drawingHandler` closure off the main thread.
    private static func renderStatusIcon(
        mode: MenuBarIconMode,
        badge: String,
        capsLockOn: Bool,
        showAlertSymbol: Bool
    ) -> NSImage {
        switch mode {
        case .symbol:
            return renderSymbolTemplate(
                capsLockOn: capsLockOn,
                showAlertSymbol: showAlertSymbol
            )
        case .language:
            return renderLanguageTemplate(
                badge: badge,
                capsLockOn: capsLockOn,
                showAlertSymbol: showAlertSymbol
            )
        case .hidden:
            return NSImage(size: NSSize(width: 1, height: 1))
        }
    }

    private static func renderSymbolTemplate(capsLockOn: Bool, showAlertSymbol: Bool) -> NSImage {
        let logicalSize = NSSize(width: 22, height: 18)
        let symbolName: String
        if showAlertSymbol {
            symbolName = "exclamationmark.triangle"
        } else if capsLockOn {
            symbolName = "capslock.fill"
        } else {
            symbolName = "capslock"
        }
        let symbolImage = templateSymbol(named: symbolName, pointSize: 13, weight: .medium)

        return makeTemplateImage(size: logicalSize) { _ in
            guard let symbolImage else { return }
            let symbolSize = symbolImage.size
            let rect = NSRect(
                x: (logicalSize.width - symbolSize.width) / 2,
                y: (logicalSize.height - symbolSize.height) / 2,
                width: symbolSize.width,
                height: symbolSize.height
            )
            symbolImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    private static func renderLanguageTemplate(
        badge: String,
        capsLockOn: Bool,
        showAlertSymbol: Bool
    ) -> NSImage {
        let displayText: String
        if badge == "EN" {
            displayText = "A"
        } else if badge == "한" || badge == "A" {
            displayText = badge
        } else {
            displayText = String(badge.prefix(2))
        }

        let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black,
        ]
        let textSize = (displayText as NSString).size(withAttributes: attrs)

        let indicatorName: String?
        if showAlertSymbol {
            indicatorName = "exclamationmark.triangle"
        } else if capsLockOn {
            indicatorName = "capslock"
        } else {
            indicatorName = nil
        }
        let indicatorImage = indicatorName.flatMap {
            templateSymbol(named: $0, pointSize: 10, weight: .medium)
        }
        let indicatorSize = indicatorImage?.size ?? .zero
        let indicatorGap: CGFloat = indicatorImage == nil ? 0 : 2
        let sidePadding: CGFloat = 4
        let cellWidth: CGFloat = 14
        let imageHeight: CGFloat = 18
        let imageWidth = sidePadding * 2 + cellWidth + indicatorGap + indicatorSize.width
        let logicalSize = NSSize(width: ceil(imageWidth), height: imageHeight)

        return makeTemplateImage(size: logicalSize) { _ in
            let textOrigin = NSPoint(
                x: sidePadding + (cellWidth - textSize.width) / 2,
                y: (imageHeight - textSize.height) / 2
            )
            (displayText as NSString).draw(at: textOrigin, withAttributes: attrs)

            if let indicatorImage {
                let rect = NSRect(
                    x: sidePadding + cellWidth + indicatorGap,
                    y: (imageHeight - indicatorSize.height) / 2,
                    width: indicatorSize.width,
                    height: indicatorSize.height
                )
                indicatorImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }
        }
    }

    private static func templateSymbol(
        named name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight
    ) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        let palette = NSImage.SymbolConfiguration(paletteColors: [NSColor.black])
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight).applying(palette)
        return base.withSymbolConfiguration(config)
    }

    private static func makeTemplateImage(
        size logicalSize: NSSize,
        draw: (CGContext) -> Void
    ) -> NSImage {
        let image = NSImage(size: logicalSize)
        for scaleFactor in [1, 2] {
            let pixelsWide = max(1, Int((logicalSize.width * CGFloat(scaleFactor)).rounded()))
            let pixelsHigh = max(1, Int((logicalSize.height * CGFloat(scaleFactor)).rounded()))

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
                draw(ctx)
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
        guard preferences.hasCompletedWizard else {
            openWizardWindow()
            return
        }

        capturePreviousFrontmostAppIfNeeded()
        coordinator.refreshConflicts()
        coordinator.refreshLaunchAtLoginStatus()

        if let existing = settingsWindow {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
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
        hostingController.sizingOptions = []

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 506),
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
        window.setContentSize(NSSize(width: 400, height: 506))

        self.settingsWindow = window
        window.layoutIfNeeded()
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func openWizardWindow() {
        capturePreviousFrontmostAppIfNeeded()
        coordinator.refreshConflicts()
        coordinator.refreshLaunchAtLoginStatus()

        if let existing = wizardWindow {
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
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
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 320),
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
            Self.resizeWizardWindow(window, toContentHeight: size.height)
        }

        self.wizardWindow = window
        window.layoutIfNeeded()
        Self.resizeWizardWindow(window, toContentHeight: hostingController.preferredContentSize.height)
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private static func resizeWizardWindow(_ window: NSWindow, toContentHeight height: CGFloat) {
        let clampedHeight = min(max(height, 320), 360)
        let targetSize = NSSize(width: 380, height: clampedHeight)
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
            coordinator.cancelHUDPreview()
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
