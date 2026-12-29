import AppKit
import Core
import CoreGraphics
import QuartzCore

@MainActor
final class HUDPanelController {
    enum Payload: Equatable {
        case language(badge: String)
        case capsLock(enabled: Bool)

        var text: String {
            switch self {
            case .language(let badge):
                return badge
            case .capsLock(let enabled):
                return enabled ? "대문자 잠금" : "대문자 해제"
            }
        }

        var visualState: HUDVisualState {
            switch self {
            case .language(let badge):
                switch badge {
                case "한": return .korean
                case "A", "EN": return .english
                default: return .other(badge)
                }
            case .capsLock(let enabled):
                return enabled ? .capsLock : .capsUnlock
            }
        }
    }

    private final class NonActivatingHUDPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }

        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
            frameRect
        }
    }

    private final class HUDEffectView: NSVisualEffectView {
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateBorderColor()
        }

        func updateBorderColor() {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let color = isDark
                ? NSColor.white.withAlphaComponent(0.14)
                : NSColor.black.withAlphaComponent(0.08)
            layer?.borderColor = color.cgColor
        }
    }

    private final class HUDCanvasView: NSView {
        var renderer: ((CGContext, CGSize) -> Void)?

        override var isFlipped: Bool { true }
        override var isOpaque: Bool { false }

        override func draw(_ dirtyRect: NSRect) {
            guard let cg = NSGraphicsContext.current?.cgContext else { return }
            renderer?(cg, bounds.size)
        }
    }

    private enum Mode {
        case hidden
        case real
        case preview
    }

    private var panel: NonActivatingHUDPanel?
    private var effectView: HUDEffectView?
    private var canvasView: HUDCanvasView?

    private var mode: Mode = .hidden
    private var renderTheme: HUDTheme = .minimal
    private var currentState: HUDVisualState = .korean
    private var previousState: HUDVisualState?
    private var realLastLanguageState: HUDVisualState = .korean
    private var previewLanguageState: HUDVisualState = .korean
    private var capsUnlockFallbackLanguageState: HUDVisualState?
    private var splitFlapRapidReentry = false

    private var showStartMs: Double = 0
    private var stageStartMs: Double = 0
    private var entranceFromAlpha: CGFloat = 0
    private var panelAlpha: CGFloat = 0
    private var isPanelVisible = false
    private var previewStage: Int = 0
    private var timer: Timer?
    private var generation: UInt64 = 0

    // Continuity fields
    private var mechanicalStartX: CGFloat?
    private var mochiStartScaleX: CGFloat = 1
    private var mochiStartScaleY: CGFloat = 1
    private var mochiAtMaxSquish = false
    private static let mochiMaxFitScaleX: CGFloat =
        (MochiKeycapTheme.canvasSize.width / MochiKeycapTheme.scale / 2) / (46 + 0.75)
    private var stampAngleDegrees: Double = -2.5
    private var stampStartScale: CGFloat = 1.08
    private var stampStartYOffset: CGFloat = -6
    private var stampStartPointAlpha: CGFloat = 0.6
    private var stampIsFirstState = true
    private var shibaJumpStartMs: Double = 0
    private var catFoldStartMs: Double = 1_100
    private var catReopenFromHeight: CGFloat?
    private var catReopenFromYOffset: CGFloat?
    private var notchLayout: NotchAttachmentLayout = .fallback

    var feedbackController: FeedbackController?

    // MARK: - Public API

    static func isHUDWindow(_ window: NSWindow) -> Bool {
        window is NonActivatingHUDPanel
    }

    var isPresentingPreview: Bool {
        mode == .preview
    }

    func showReal(
        state: HUDVisualState,
        theme: HUDTheme,
        on screen: NSScreen?,
        fallbackLanguageState: HUDVisualState? = nil
    ) {
        let now = CACurrentMediaTime() * 1_000.0
        let wasVisible = isPanelVisible && mode != .hidden
        let oldAnimation = wasVisible ? makeAnimation(nowMs: now) : nil
        let oldState = currentState
        let previousStageStartMs = stageStartMs

        if state.isLanguage {
            realLastLanguageState = state
            capsUnlockFallbackLanguageState = nil
        } else if state == .capsUnlock {
            if let fallbackLanguageState, fallbackLanguageState.isLanguage {
                capsUnlockFallbackLanguageState = fallbackLanguageState
            } else {
                capsUnlockFallbackLanguageState = nil
            }
        }

        ensurePanelCreated()
        guard let panel else { return }

        // Cancel any running demonstration cleanly.
        generation &+= 1
        mode = .real

        let resolvedTheme = effectiveTheme(for: state, requested: theme)
        renderTheme = resolvedTheme
        splitFlapRapidReentry = wasVisible
            && now >= previousStageStartMs
            && (now - previousStageStartMs) <= 140

        // Capture continuity before resetting clocks.
        if resolvedTheme == .mechanicalSwitcher {
            if let oldAnimation {
                mechanicalStartX = MechanicalSwitcherTheme.currentPlateX(animation: oldAnimation)
            } else {
                mechanicalStartX = nil
            }
        } else {
            mechanicalStartX = nil
        }

        if let oldAnimation {
            let (sx, sy) = MochiKeycapTheme.squishScale(for: oldAnimation)
            mochiStartScaleX = sx
            mochiStartScaleY = sy
            mochiAtMaxSquish = oldAnimation.stateElapsedMs >= 45
                && oldAnimation.stateElapsedMs < 110
                && sx >= Self.mochiMaxFitScaleX
            let press = PostageStampTheme.pressState(elapsedMs: oldAnimation.stateElapsedMs)
            stampStartScale = press.scale
            stampStartYOffset = press.yOffset
            stampStartPointAlpha = press.pointAlpha
            stampAngleDegrees = PostageStampTheme.nextAngleDegrees(after: oldAnimation)
            stampIsFirstState = false
        } else {
            mochiStartScaleX = 1
            mochiStartScaleY = 1
            mochiAtMaxSquish = false
            stampAngleDegrees = -2.5
            stampStartScale = 1.08
            stampStartYOffset = -6
            stampStartPointAlpha = 0.6
            stampIsFirstState = true
        }

        if resolvedTheme == .notchMochiCat {
            if let oldAnimation, wasVisible {
                let oldHeight = NotchMochiCatTheme.height(for: oldAnimation)
                catReopenFromHeight = oldHeight < 43.5 ? oldHeight : 44
                catReopenFromYOffset = NotchMochiCatTheme.yOffset(for: oldAnimation)
            } else {
                catReopenFromHeight = nil
                catReopenFromYOffset = nil
            }
            catFoldStartMs = 1_100
        } else {
            catReopenFromHeight = nil
            catReopenFromYOffset = nil
            catFoldStartMs = 1_100
        }

        if resolvedTheme == .pixelShiba, let oldAnimation, wasVisible {
            let jumpProgress = oldAnimation.visibleElapsedMs - oldAnimation.shibaJumpStartMs
            if jumpProgress > 0 && jumpProgress < 120 {
                // Keep the in-flight jump; it continues relative to the new visible clock.
                shibaJumpStartMs = -jumpProgress
            } else {
                shibaJumpStartMs = 0
            }
        } else {
            shibaJumpStartMs = 0
        }

        previousState = wasVisible ? oldState : nil
        if resolvedTheme == .notchMochiCat && wasVisible, oldState == state {
            previousState = oldState
        }

        currentState = state
        stageStartMs = now
        showStartMs = now
        previewStage = 0
        let skipAlphaFade = resolvedTheme == .notchMochiCat && !reduceMotion
        entranceFromAlpha = skipAlphaFade ? 1 : (wasVisible ? panelAlpha : 0)
        if skipAlphaFade {
            panelAlpha = 1
        } else if !wasVisible {
            panelAlpha = 0
        }

        configurePanelAppearance(panel, theme: resolvedTheme)
        layoutPanel(panel, theme: resolvedTheme, state: themeState(state, for: resolvedTheme), screen: screen)
        panel.alphaValue = panelAlpha
        panel.orderFrontRegardless()
        isPanelVisible = true
        startTimer()
        renderNow(nowMs: now)
    }

    func previewCurrentTheme(theme: HUDTheme, feedbackMode: SwitchFeedbackMode, screen: NSScreen?) {
        _ = feedbackMode
        let now = CACurrentMediaTime() * 1_000.0
        ensurePanelCreated()
        guard let panel else { return }

        generation &+= 1
        timer?.invalidate()
        timer = nil

        mode = .preview
        previewLanguageState = .korean
        capsUnlockFallbackLanguageState = nil
        let resolvedTheme = effectiveTheme(for: .korean, requested: theme)
        renderTheme = resolvedTheme
        currentState = .korean
        previousState = nil
        previewStage = 0
        splitFlapRapidReentry = false
        showStartMs = now
        stageStartMs = now
        let skipAlphaFade = resolvedTheme == .notchMochiCat && !reduceMotion
        entranceFromAlpha = skipAlphaFade ? 1 : 0
        panelAlpha = skipAlphaFade ? 1 : 0
        mechanicalStartX = nil
        mochiStartScaleX = 1
        mochiStartScaleY = 1
        mochiAtMaxSquish = false
        stampAngleDegrees = -2.5
        stampStartScale = 1.08
        stampStartYOffset = -6
        stampStartPointAlpha = 0.6
        stampIsFirstState = true
        shibaJumpStartMs = 0
        catReopenFromHeight = nil
        catReopenFromYOffset = nil
        catFoldStartMs = 1_640

        configurePanelAppearance(panel, theme: resolvedTheme)
        layoutPanel(panel, theme: resolvedTheme, state: .korean, screen: screen)
        panel.alphaValue = panelAlpha
        panel.orderFrontRegardless()
        isPanelVisible = true
        startTimer()
        renderNow(nowMs: now)
    }

    func cancelPreview() {
        guard mode == .preview else { return }
        generation &+= 1
        hidePanelImmediately()
    }

    func hideImmediately() {
        generation &+= 1
        hidePanelImmediately()
    }

    func teardown() {
        generation &+= 1
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        effectView = nil
        canvasView = nil
        isPanelVisible = false
        mode = .hidden
        panelAlpha = 0
    }

    // MARK: - Panel Construction

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let initialFrame = NSRect(x: 0, y: 0, width: 60, height: 34)
        let hudPanel = NonActivatingHUDPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isFloatingPanel = true
        hudPanel.level = .statusBar
        hudPanel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .transient,
        ]
        hudPanel.ignoresMouseEvents = true
        hudPanel.hidesOnDeactivate = false
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = false
        hudPanel.isReleasedWhenClosed = false
        hudPanel.animationBehavior = .none

        let container = NSView(frame: initialFrame)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        hudPanel.contentView = container

        let glass = HUDEffectView(frame: initialFrame)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.masksToBounds = true
        glass.layer?.borderWidth = 1.0 / max(1.0, NSScreen.main?.backingScaleFactor ?? 2.0)
        glass.autoresizingMask = [.width, .height]
        glass.updateBorderColor()
        container.addSubview(glass)

        let canvas = HUDCanvasView(frame: initialFrame)
        canvas.autoresizingMask = [.width, .height]
        canvas.wantsLayer = true
        canvas.layer?.backgroundColor = NSColor.clear.cgColor
        canvas.alphaValue = 1
        canvas.renderer = { [weak self] cg, size in
            self?.renderCanvas(cg: cg, size: size)
        }
        container.addSubview(canvas)

        self.panel = hudPanel
        self.effectView = glass
        self.canvasView = canvas
    }

    private func configurePanelAppearance(_ panel: NonActivatingHUDPanel, theme: HUDTheme) {
        let minimal = theme == .minimal
        panel.hasShadow = minimal
        panel.invalidateShadow()
        if let effectView {
            let fallback = minimal && reduceTransparency
            effectView.isHidden = !minimal || fallback
            effectView.layer?.cornerRadius = 17
            effectView.layer?.cornerCurve = .continuous
            effectView.updateBorderColor()
        }
        canvasView?.layer?.backgroundColor = NSColor.clear.cgColor
    }

    // MARK: - Layout

    private var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func themeState(_ state: HUDVisualState, for theme: HUDTheme) -> HUDVisualState {
        guard theme != .minimal else { return state }
        if state == .capsUnlock {
            let languageState: HUDVisualState
            if mode == .preview {
                languageState = previewLanguageState
            } else if let fallback = capsUnlockFallbackLanguageState, fallback.isLanguage {
                languageState = fallback
            } else {
                languageState = realLastLanguageState
            }
            return languageState.isLanguage ? languageState : .korean
        }
        return state
    }

    private func effectiveTheme(for state: HUDVisualState, requested: HUDTheme) -> HUDTheme {
        if case .other = state {
            return .minimal
        }
        if requested != .minimal, case .other = themeState(state, for: requested) {
            return .minimal
        }
        return requested
    }

    private func layoutPanel(_ panel: NonActivatingHUDPanel, theme: HUDTheme, state: HUDVisualState, screen: NSScreen?) {
        guard let targetScreen = screen ?? activeScreen() else { return }
        let resolvedTheme = effectiveTheme(for: state, requested: theme)
        let visible = targetScreen.visibleFrame
        let size: CGSize
        let origin: CGPoint

        switch resolvedTheme {
        case .minimal:
            size = MinimalTheme.canvasSize(for: state)
            origin = CGPoint(
                x: round(visible.midX - size.width / 2),
                y: round(visible.maxY - 20 - size.height)
            )
        case .mechanicalSwitcher:
            size = MechanicalSwitcherTheme.canvasSize
            let body = MechanicalSwitcherTheme.bodyRect
            origin = CGPoint(
                x: round(visible.midX - body.midX),
                y: round(visible.minY)
            )
        case .splitFlap:
            size = SplitFlapTheme.canvasSize
            let body = SplitFlapTheme.bodyRect
            origin = CGPoint(
                x: round(visible.midX - body.midX),
                y: round(visible.minY)
            )
        case .notchMochiCat:
            let layout = NotchLayoutResolver.resolve(
                screenFrame: Self.screenRect(from: targetScreen.frame),
                visibleFrame: Self.screenRect(from: visible),
                safeAreaTop: Double(targetScreen.safeAreaInsets.top),
                auxiliaryTopLeft: targetScreen.auxiliaryTopLeftArea.map(Self.screenRect(from:)),
                auxiliaryTopRight: targetScreen.auxiliaryTopRightArea.map(Self.screenRect(from:))
            )
            notchLayout = layout
            size = CGSize(width: layout.panelFrame.width, height: layout.panelFrame.height)
            origin = CGPoint(x: layout.panelFrame.x, y: layout.panelFrame.y)
        case .pixelShiba:
            size = PixelShibaTheme.canvasSize(for: state)
            origin = CGPoint(
                x: round(visible.midX - size.width / 2),
                y: round(visible.minY)
            )
        case .mochiKeycap:
            size = MochiKeycapTheme.canvasSize
            origin = CGPoint(
                x: round(visible.midX - size.width / 2),
                y: round(visible.minY + MochiKeycapTheme.bottomGap)
            )
        case .postageStamp:
            size = PostageStampTheme.canvasSize
            let body = PostageStampTheme.bodyRect
            origin = CGPoint(
                x: round(visible.midX - body.midX),
                y: round(visible.minY)
            )
        }

        let frame = NSRect(x: origin.x, y: origin.y, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        if let effectView {
            effectView.frame = NSRect(origin: .zero, size: size)
            effectView.layer?.cornerRadius = resolvedTheme == .minimal ? size.height / 2 : 0
            effectView.layer?.borderWidth = 1.0 / max(1.0, targetScreen.backingScaleFactor)
        }
        canvasView?.frame = NSRect(origin: .zero, size: size)
        panel.invalidateShadow()
    }

    private static func screenRect(from rect: CGRect) -> ScreenRect {
        ScreenRect(
            x: Double(rect.minX),
            y: Double(rect.minY),
            width: Double(rect.width),
            height: Double(rect.height)
        )
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    // MARK: - Animation Loop

    private func startTimer() {
        timer?.invalidate()
        let expectedGeneration = generation
        let newTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == expectedGeneration else { return }
                self.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        guard mode != .hidden, isPanelVisible else { return }
        let now = CACurrentMediaTime() * 1_000.0
        let visibleElapsed = now - showStartMs

        if mode == .preview {
            if previewStage == 0 && visibleElapsed >= 600 {
                advancePreviewStage(to: 1)
            } else if previewStage == 1 && visibleElapsed >= 1_200 {
                advancePreviewStage(to: 2)
            }
            if visibleElapsed >= 1_780 {
                hidePanelImmediately()
                return
            }
        } else if mode == .real {
            let duration: Double = (renderTheme == .notchMochiCat && !reduceMotion) ? 1_240 : 580
            if visibleElapsed >= duration {
                hidePanelImmediately()
                return
            }
        }

        renderNow(nowMs: now)
    }

    private func advancePreviewStage(to stage: Int) {
        let now = CACurrentMediaTime() * 1_000.0
        let oldAnimation = makeAnimation(nowMs: now)
        let oldState = currentState
        let previousStageStartMs = stageStartMs

        if renderTheme == .mechanicalSwitcher {
            mechanicalStartX = MechanicalSwitcherTheme.currentPlateX(animation: oldAnimation)
        }
        let (sx, sy) = MochiKeycapTheme.squishScale(for: oldAnimation)
        mochiStartScaleX = sx
        mochiStartScaleY = sy
        mochiAtMaxSquish = oldAnimation.stateElapsedMs >= 45
            && oldAnimation.stateElapsedMs < 110
            && sx >= Self.mochiMaxFitScaleX
        let press = PostageStampTheme.pressState(elapsedMs: oldAnimation.stateElapsedMs)
        stampStartScale = press.scale
        stampStartYOffset = press.yOffset
        stampStartPointAlpha = press.pointAlpha
        stampAngleDegrees = PostageStampTheme.nextAngleDegrees(after: oldAnimation)
        stampIsFirstState = false

        if renderTheme == .pixelShiba {
            shibaJumpStartMs = oldAnimation.visibleElapsedMs
        }

        previousState = oldState
        currentState = (stage == 1) ? .english : .capsLock
        if currentState.isLanguage {
            previewLanguageState = currentState
        }
        previewStage = stage
        stageStartMs = now
        splitFlapRapidReentry = now >= previousStageStartMs
            && (now - previousStageStartMs) <= 140

        if let panel {
            let mapped = themeState(currentState, for: renderTheme)
            layoutPanel(panel, theme: renderTheme, state: mapped, screen: panel.screen)
        }
        renderNow(nowMs: now)
    }

    private func hidePanelImmediately() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        isPanelVisible = false
        mode = .hidden
        panelAlpha = 0
    }

    private func makeAnimation(nowMs: Double) -> HUDThemeAnimation {
        let isDark = panel?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let mappedState = themeState(currentState, for: renderTheme)
        let mappedPrevious = previousState.map { themeState($0, for: renderTheme) }
        return HUDThemeAnimation(
            state: mappedState,
            previousState: mappedPrevious,
            stateElapsedMs: max(0, nowMs - stageStartMs),
            visibleElapsedMs: max(0, nowMs - showStartMs),
            reduceMotion: reduceMotion,
            isDark: isDark,
            backingScale: max(1, panel?.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2),
            accentReducedTransparency: reduceTransparency,
            forceOpaqueFallback: reduceTransparency,
            isCapsUnlockTransition: currentState == .capsUnlock,
            notchLayout: notchLayout,
            mechanicalStartX: mechanicalStartX,
            mochiStartScaleX: mochiStartScaleX,
            mochiStartScaleY: mochiStartScaleY,
            mochiAtMaxSquish: mochiAtMaxSquish,
            stampAngleDegrees: stampAngleDegrees,
            stampStartScale: stampStartScale,
            stampStartYOffset: stampStartYOffset,
            stampStartPointAlpha: stampStartPointAlpha,
            stampIsFirstState: stampIsFirstState,
            shibaJumpStartMs: shibaJumpStartMs,
            catFoldStartMs: catFoldStartMs,
            catReopenFromHeight: catReopenFromHeight,
            catReopenFromYOffset: catReopenFromYOffset,
            splitFlapRapidReentry: splitFlapRapidReentry
        )
    }

    private func renderNow(nowMs: Double) {
        guard let panel, let canvasView else { return }
        let visibleElapsed = max(0, nowMs - showStartMs)
        let alpha: CGFloat
        if renderTheme == .notchMochiCat && !reduceMotion {
            alpha = 1
        } else {
            let entrance = HUDMotion.easeOut(HUDMotion.clamp(visibleElapsed / 80.0))
            let baseAlpha = entranceFromAlpha + (1 - entranceFromAlpha) * CGFloat(entrance)

            if mode == .preview {
                var fade: CGFloat = 1
                if visibleElapsed > 1_600 {
                    fade = 1 - CGFloat(HUDMotion.easeIn(HUDMotion.clamp((visibleElapsed - 1_600) / 180.0)))
                }
                alpha = baseAlpha * fade
            } else {
                var fade: CGFloat = 1
                if visibleElapsed > 400 {
                    fade = 1 - CGFloat(HUDMotion.easeIn(HUDMotion.clamp((visibleElapsed - 400) / 180.0)))
                }
                alpha = baseAlpha * fade
            }
        }

        panelAlpha = alpha
        panel.alphaValue = alpha
        canvasView.needsDisplay = true
    }

    private func renderCanvas(cg: CGContext, size: CGSize) {
        let now = CACurrentMediaTime() * 1_000.0
        let animation = makeAnimation(nowMs: now)
        let resolvedTheme = effectiveTheme(for: animation.state, requested: renderTheme)
        switch resolvedTheme {
        case .minimal:
            MinimalTheme.draw(cg: cg, size: size, animation: animation)
        case .mechanicalSwitcher:
            MechanicalSwitcherTheme.draw(cg: cg, size: size, animation: animation)
        case .splitFlap:
            SplitFlapTheme.draw(cg: cg, size: size, animation: animation)
        case .notchMochiCat:
            NotchMochiCatTheme.draw(cg: cg, size: size, animation: animation)
        case .pixelShiba:
            PixelShibaTheme.draw(cg: cg, size: size, animation: animation)
        case .mochiKeycap:
            MochiKeycapTheme.draw(cg: cg, size: size, animation: animation)
        case .postageStamp:
            PostageStampTheme.draw(cg: cg, size: size, animation: animation)
        }
    }
}
