import AppKit
import Core
import Observation
import SwiftUI

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate, NSWindowDelegate {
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

    private func updateStatusBarAppearance() {
        guard let button = statusItem.button else { return }

        let badge = coordinator.currentBadgeText
        let capsOn = coordinator.isCapsLockEngaged
        let hasBlocker = coordinator.hasBlockerConflict || coordinator.hasEngineFailure
        let hasWarning = coordinator.hasWarningConflict || coordinator.hasKeyboardWarning
        let isPaused = coordinator.isPaused

        button.title = ""
        button.image = Self.renderStatusBadgeImage(
            text: badge,
            capsLockOn: capsOn,
            showAlertDot: hasBlocker || hasWarning,
            isBlocker: hasBlocker,
            isPaused: isPaused
        )
        button.imagePosition = .imageOnly
        button.toolTip = "CapSnap · \(coordinator.currentSourceName) · \(coordinator.tierSummaryTitle)"
    }

    /// Thread defense: eagerly rasterizes 1x and 2x static `NSBitmapImageRep` representations
    /// on `@MainActor` so AppKit never invokes a lazy `drawingHandler` closure off the main thread.
    private static func renderStatusBadgeImage(
        text: String,
        capsLockOn: Bool,
        showAlertDot: Bool,
        isBlocker: Bool,
        isPaused: Bool
    ) -> NSImage {
        let displayText = capsLockOn ? "\(text)⇪" : text
        let baseFont = NSFont.systemFont(ofSize: 10.5, weight: .bold)
        let font: NSFont
        if let desc = baseFont.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: desc, size: 10.5) {
            font = rounded
        } else {
            font = baseFont
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black,
            .kern: capsLockOn ? 0.3 : 0.0,
        ]
        let textSize = (displayText as NSString).size(withAttributes: attrs)
        let capWidth = max(23, ceil(textSize.width) + 10)
        let imageWidth = capWidth + (showAlertDot ? 3 : 1)
        let imageHeight: CGFloat = 18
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

                let alpha: CGFloat = isPaused ? 0.45 : 1.0
                let strokeColor = NSColor.black.withAlphaComponent(alpha)

                let keycapRect = NSRect(
                    x: 0.75,
                    y: 2.25,
                    width: capWidth - 1.5,
                    height: imageHeight - 4.5
                )
                let path = NSBezierPath(roundedRect: keycapRect, xRadius: 4.2, yRadius: 4.2)
                path.lineWidth = 1.25
                if isPaused {
                    let dash: [CGFloat] = [2.2, 1.6]
                    path.setLineDash(dash, count: dash.count, phase: 0)
                }
                strokeColor.setStroke()
                path.stroke()

                let textAttrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: strokeColor,
                    .kern: capsLockOn ? 0.3 : 0.0,
                ]
                let drawOrigin = NSPoint(
                    x: keycapRect.midX - textSize.width / 2,
                    y: keycapRect.midY - textSize.height / 2 + 0.2
                )
                (displayText as NSString).draw(at: drawOrigin, withAttributes: textAttrs)

                if showAlertDot {
                    let dotRadius: CGFloat = isBlocker ? 2.6 : 2.2
                    let dotCenter = CGPoint(
                        x: keycapRect.maxX - 0.5,
                        y: keycapRect.maxY - 0.5
                    )

                    ctx.saveGState()
                    ctx.setBlendMode(.clear)
                    let cutoutRect = CGRect(
                        x: dotCenter.x - (dotRadius + 1.2),
                        y: dotCenter.y - (dotRadius + 1.2),
                        width: (dotRadius + 1.2) * 2,
                        height: (dotRadius + 1.2) * 2
                    )
                    ctx.fillEllipse(in: cutoutRect)
                    ctx.restoreGState()

                    NSColor.black.setFill()
                    let dotRect = CGRect(
                        x: dotCenter.x - dotRadius,
                        y: dotCenter.y - dotRadius,
                        width: dotRadius * 2,
                        height: dotRadius * 2
                    )
                    ctx.fillEllipse(in: dotRect)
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

        let statusHeadline: String
        if coordinator.isPaused {
            statusHeadline = "CapSnap · 일시 중지됨"
        } else if coordinator.hasBlockerConflict {
            let blockers = coordinator.conflicts.filter { $0.severity == .blocker }.count
            statusHeadline = "CapSnap · 차단 충돌 \(blockers)건 감지됨"
        } else if coordinator.hasEngineFailure {
            statusHeadline = "CapSnap · 매핑 적용 실패/보류"
        } else if coordinator.hasKeyboardWarning {
            if coordinator.mappedKeyboardCount == 0 {
                statusHeadline = "CapSnap · 매핑된 로컬 키보드 0대"
            } else {
                statusHeadline = "CapSnap · 일부 키보드 적용 주의"
            }
        } else if coordinator.hasWarningConflict {
            statusHeadline = "CapSnap · 주의 항목 \(coordinator.conflicts.count)건"
        } else {
            statusHeadline = "CapSnap · \(coordinator.tierSummaryTitle)"
        }

        let headerItem = NSMenuItem(title: statusHeadline, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        let capsSuffix = coordinator.isCapsLockEngaged ? " · ⇪ 대문자 켜짐" : ""
        let detailText = "\(coordinator.mappingSummaryText) · 입력: \(coordinator.currentSourceName)\(capsSuffix)"
        let detailItem = NSMenuItem(title: detailText, action: nil, keyEquivalent: "")
        detailItem.isEnabled = false
        menu.addItem(detailItem)

        if let alertMessage = coordinator.statusAlertMessage {
            let alertItem = NSMenuItem(title: "⚠ \(alertMessage)", action: nil, keyEquivalent: "")
            alertItem.isEnabled = false
            menu.addItem(alertItem)
        }

        menu.addItem(.separator())

        let recoverItem = NSMenuItem(
            title: "지금 복구 (매핑 재적용 + 대문자 해제)",
            action: #selector(handleRecoverNow),
            keyEquivalent: ""
        )
        recoverItem.target = self
        menu.addItem(recoverItem)

        let rescanItem = NSMenuItem(
            title: "충돌 다시 검사",
            action: #selector(handleRefreshConflicts),
            keyEquivalent: ""
        )
        rescanItem.target = self
        menu.addItem(rescanItem)

        let pauseTitle = coordinator.isPaused ? "재개" : "일시 중지"
        let pauseItem = NSMenuItem(
            title: pauseTitle,
            action: #selector(handleTogglePause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let wizardItem = NSMenuItem(
            title: "설정 마법사...",
            action: #selector(handleOpenWizard),
            keyEquivalent: ""
        )
        wizardItem.target = self
        menu.addItem(wizardItem)

        let settingsItem = NSMenuItem(
            title: "설정...",
            action: #selector(handleOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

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

    @objc private func handleRefreshConflicts() {
        coordinator.refreshConflicts()
        if !coordinator.conflicts.isEmpty || coordinator.hasEngineFailure || coordinator.hasKeyboardWarning {
            openSettingsWindow()
        }
    }

    @objc private func handleTogglePause() {
        coordinator.togglePause()
    }

    @objc private func handleOpenWizard() {
        openWizardWindow()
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
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "CapSnap 설정"
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.delegate = self
        window.center()

        self.settingsWindow = window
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
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 530, height: 640),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "CapSnap 설정 마법사"
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentViewController = hostingController
        window.delegate = self
        window.center()

        self.wizardWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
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
