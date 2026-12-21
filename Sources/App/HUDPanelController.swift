import AppKit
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
                return enabled ? "CAPS ON" : "CAPS OFF"
            }
        }

        var accentColor: NSColor {
            switch self {
            case .language(let badge):
                if badge == "한" {
                    return NSColor(srgbRed: 0.35, green: 0.65, blue: 1.0, alpha: 1.0)
                }
                return NSColor(srgbRed: 0.25, green: 0.88, blue: 0.65, alpha: 1.0)
            case .capsLock(let enabled):
                return enabled
                    ? NSColor(srgbRed: 1.0, green: 0.73, blue: 0.24, alpha: 1.0)
                    : NSColor(srgbRed: 0.74, green: 0.78, blue: 0.85, alpha: 0.92)
            }
        }

        var symbolName: String? {
            switch self {
            case .language:
                return nil
            case .capsLock(let enabled):
                return enabled ? "capslock.fill" : "capslock"
            }
        }
    }

    private final class NonActivatingHUDPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private static let capsuleHeight: CGFloat = 38
    private static let outerInset: CGFloat = 10

    private var panel: NonActivatingHUDPanel?
    private var scaleHostView: NSView?
    private var effectView: NSVisualEffectView?
    private var dotView: NSView?
    private var iconView: NSImageView?
    private var labelField: NSTextField?

    private var dismissTask: Task<Void, Never>?
    private var presentationGeneration: UInt64 = 0

    func show(_ payload: Payload) {
        ensurePanelCreated()
        guard let panel,
              let scaleHostView,
              let effectView,
              let dotView,
              let iconView,
              let labelField else {
            return
        }

        dismissTask?.cancel()
        presentationGeneration &+= 1
        let currentGen = presentationGeneration

        configureContent(
            payload: payload,
            panel: panel,
            scaleHostView: scaleHostView,
            effectView: effectView,
            dotView: dotView,
            iconView: iconView,
            labelField: labelField
        )

        positionPanelOnActiveScreen(panel)

        let wasVisible = panel.isVisible && panel.alphaValue > 0.15
        if !wasVisible {
            panel.alphaValue = 0.0
        }

        // Never call makeKeyAndOrderFront or NSApp.activate (Zero Focus Steal).
        panel.orderFrontRegardless()

        animateEntrance(panel: panel, scaleHostView: scaleHostView, fromPop: !wasVisible)

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self, self.presentationGeneration == currentGen else {
                return
            }
            self.fadeOut(generation: currentGen)
        }
    }

    func teardown() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
        panel = nil
        scaleHostView = nil
        effectView = nil
        dotView = nil
        iconView = nil
        labelField = nil
    }

    // MARK: - Panel Construction

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let initialFrame = NSRect(x: 0, y: 0, width: 140, height: Self.capsuleHeight + Self.outerInset * 2)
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
        hudPanel.hasShadow = true
        hudPanel.isReleasedWhenClosed = false
        hudPanel.animationBehavior = .none
        hudPanel.appearance = NSAppearance(named: .vibrantDark)

        let rootView = NSView(frame: initialFrame)
        rootView.wantsLayer = true
        hudPanel.contentView = rootView

        let hostView = NSView(frame: initialFrame.insetBy(dx: Self.outerInset, dy: Self.outerInset))
        hostView.wantsLayer = true
        rootView.addSubview(hostView)

        let glass = NSVisualEffectView(frame: hostView.bounds)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.appearance = NSAppearance(named: .vibrantDark)
        glass.wantsLayer = true
        glass.layer?.cornerRadius = Self.capsuleHeight / 2
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        glass.layer?.borderWidth = 1.0
        glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        hostView.addSubview(glass)

        let dot = NSView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 4
        dot.layer?.masksToBounds = false
        dot.layer?.shadowOffset = .zero
        dot.layer?.shadowRadius = 5
        dot.layer?.shadowOpacity = 0.75
        glass.addSubview(dot)

        let icon = NSImageView(frame: .zero)
        icon.imageScaling = .scaleProportionallyDown
        glass.addSubview(icon)

        let label = NSTextField(labelWithString: "")
        label.alignment = .center
        label.textColor = NSColor.white.withAlphaComponent(0.96)
        label.lineBreakMode = .byClipping
        glass.addSubview(label)

        self.panel = hudPanel
        self.scaleHostView = hostView
        self.effectView = glass
        self.dotView = dot
        self.iconView = icon
        self.labelField = label
    }

    private func configureContent(
        payload: Payload,
        panel: NonActivatingHUDPanel,
        scaleHostView: NSView,
        effectView: NSVisualEffectView,
        dotView: NSView,
        iconView: NSImageView,
        labelField: NSTextField
    ) {
        let isCapsPayload: Bool
        if case .capsLock = payload {
            isCapsPayload = true
        } else {
            isCapsPayload = false
        }

        let fontSize: CGFloat = isCapsPayload ? 13.5 : 15.5
        let font = Self.roundedBoldFont(size: fontSize)
        let tracking: CGFloat = isCapsPayload ? 0.6 : 0.1

        let attrText = NSAttributedString(
            string: payload.text,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.white.withAlphaComponent(0.96),
                .kern: tracking,
            ]
        )
        labelField.attributedStringValue = attrText
        labelField.sizeToFit()

        let accent = payload.accentColor
        dotView.layer?.backgroundColor = accent.cgColor
        dotView.layer?.shadowColor = accent.cgColor

        var iconWidth: CGFloat = 0
        let iconSpacing: CGFloat = 5
        if let symbolName = payload.symbolName,
           let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .bold)
            iconView.image = baseImage.withSymbolConfiguration(config)
            iconView.contentTintColor = accent
            iconView.isHidden = false
            iconWidth = 15
        } else {
            iconView.image = nil
            iconView.isHidden = true
        }

        let horizontalPadding: CGFloat = 16
        let dotSize: CGFloat = 8
        let dotSpacing: CGFloat = 8
        let labelSize = labelField.frame.size

        let contentWidth = dotSize
            + dotSpacing
            + (iconWidth > 0 ? iconWidth + iconSpacing : 0)
            + ceil(labelSize.width)
        let capsuleWidth = max(84, horizontalPadding * 2 + contentWidth)
        let capsuleHeight = Self.capsuleHeight

        let totalWidth = capsuleWidth + Self.outerInset * 2
        let totalHeight = capsuleHeight + Self.outerInset * 2

        panel.setContentSize(NSSize(width: totalWidth, height: totalHeight))
        panel.contentView?.frame = NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight)

        let capsuleRect = NSRect(
            x: Self.outerInset,
            y: Self.outerInset,
            width: capsuleWidth,
            height: capsuleHeight
        )
        scaleHostView.frame = capsuleRect

        effectView.frame = NSRect(x: 0, y: 0, width: capsuleWidth, height: capsuleHeight)
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        var cursorX = horizontalPadding
        dotView.frame = NSRect(
            x: cursorX,
            y: (capsuleHeight - dotSize) / 2,
            width: dotSize,
            height: dotSize
        )
        cursorX += dotSize + dotSpacing

        if iconWidth > 0 {
            iconView.frame = NSRect(
                x: cursorX,
                y: (capsuleHeight - 15) / 2,
                width: iconWidth,
                height: 15
            )
            cursorX += iconWidth + iconSpacing
        }

        labelField.frame = NSRect(
            x: cursorX,
            y: round((capsuleHeight - labelSize.height) / 2),
            width: ceil(labelSize.width),
            height: ceil(labelSize.height)
        )

        panel.invalidateShadow()
    }

    private func positionPanelOnActiveScreen(_ panel: NSPanel) {
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = activeScreen else { return }
        let visible = screen.visibleFrame
        let panelSize = panel.frame.size
        let originX = round(visible.midX - panelSize.width / 2)
        let originY = round(visible.maxY - panelSize.height - 16)
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    private func animateEntrance(panel: NSPanel, scaleHostView: NSView, fromPop: Bool) {
        if let layer = scaleHostView.layer {
            layer.removeAllAnimations()
            let cx = scaleHostView.bounds.midX
            let cy = scaleHostView.bounds.midY
            let initialScale: CGFloat = fromPop ? 0.92 : 0.97

            var fromTransform = CATransform3DIdentity
            fromTransform = CATransform3DTranslate(fromTransform, cx, cy, 0)
            fromTransform = CATransform3DScale(fromTransform, initialScale, initialScale, 1.0)
            fromTransform = CATransform3DTranslate(fromTransform, -cx, -cy, 0)

            let transformAnim = CABasicAnimation(keyPath: "transform")
            transformAnim.fromValue = NSValue(caTransform3D: fromTransform)
            transformAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            transformAnim.duration = 0.14
            transformAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.transform = CATransform3DIdentity
            layer.add(transformAnim, forKey: "hudPopScale")
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        }
    }

    private func fadeOut(generation: UInt64) {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.presentationGeneration == generation else { return }
                self.panel?.orderOut(nil)
            }
        }
    }

    private static func roundedBoldFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        if let roundedDescriptor = base.fontDescriptor.withDesign(.rounded),
           let rounded = NSFont(descriptor: roundedDescriptor, size: size) {
            return rounded
        }
        return base
    }
}
