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
                return enabled ? "대문자 잠금" : "대문자 해제"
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

    private final class CapsuleEffectView: NSVisualEffectView {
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

    private static let capsuleHeight: CGFloat = 34
    private static let horizontalPadding: CGFloat = 16
    private static let minimumWidth: CGFloat = 60

    private var panel: NonActivatingHUDPanel?
    private var effectView: CapsuleEffectView?
    private var iconView: NSImageView?
    private var labelField: NSTextField?

    private var dismissTask: Task<Void, Never>?
    private var presentationGeneration: UInt64 = 0

    func show(_ payload: Payload) {
        ensurePanelCreated()
        guard let panel,
              let effectView,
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
            effectView: effectView,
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

        animateEntrance(panel: panel)

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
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
        effectView = nil
        iconView = nil
        labelField = nil
    }

    // MARK: - Panel Construction

    private func ensurePanelCreated() {
        guard panel == nil else { return }

        let initialFrame = NSRect(x: 0, y: 0, width: Self.minimumWidth, height: Self.capsuleHeight)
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

        let rootView = NSView(frame: initialFrame)
        rootView.wantsLayer = true
        hudPanel.contentView = rootView

        let glass = CapsuleEffectView(frame: initialFrame)
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        glass.layer?.cornerRadius = Self.capsuleHeight / 2
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        glass.layer?.borderWidth = 1.0
        glass.updateBorderColor()
        rootView.addSubview(glass)

        let icon = NSImageView(frame: .zero)
        icon.imageScaling = .scaleProportionallyDown
        icon.contentTintColor = .labelColor
        glass.addSubview(icon)

        let label = NSTextField(labelWithString: "")
        label.alignment = .center
        label.textColor = .labelColor
        label.lineBreakMode = .byClipping
        glass.addSubview(label)

        self.panel = hudPanel
        self.effectView = glass
        self.iconView = icon
        self.labelField = label
    }

    private func configureContent(
        payload: Payload,
        panel: NonActivatingHUDPanel,
        effectView: CapsuleEffectView,
        iconView: NSImageView,
        labelField: NSTextField
    ) {
        let fontSize: CGFloat
        let fontWeight: NSFont.Weight
        switch payload {
        case .language:
            fontSize = 15
            fontWeight = .semibold
        case .capsLock:
            fontSize = 13
            fontWeight = .medium
        }
        let font = NSFont.systemFont(ofSize: fontSize, weight: fontWeight)
        let attributed = NSAttributedString(
            string: payload.text,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor,
            ]
        )
        labelField.attributedStringValue = attributed
        labelField.sizeToFit()

        var symbolImage: NSImage?
        if let symbolName = payload.symbolName,
           let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
            symbolImage = baseImage.withSymbolConfiguration(config)
        }

        if let symbolImage {
            iconView.image = symbolImage
            iconView.contentTintColor = .labelColor
            iconView.isHidden = false
        } else {
            iconView.image = nil
            iconView.isHidden = true
        }

        let horizontalPadding = Self.horizontalPadding
        let iconSpacing: CGFloat = symbolImage == nil ? 0 : 6
        let labelSize = labelField.frame.size
        let iconSize = symbolImage?.size ?? .zero
        let contentWidth = ceil(iconSize.width) + iconSpacing + ceil(labelSize.width)
        let capsuleWidth = max(Self.minimumWidth, horizontalPadding * 2 + contentWidth)
        let capsuleHeight = Self.capsuleHeight

        panel.setContentSize(NSSize(width: capsuleWidth, height: capsuleHeight))
        panel.contentView?.frame = NSRect(x: 0, y: 0, width: capsuleWidth, height: capsuleHeight)
        effectView.frame = NSRect(x: 0, y: 0, width: capsuleWidth, height: capsuleHeight)
        effectView.updateBorderColor()

        var cursorX = round((capsuleWidth - contentWidth) / 2)
        if symbolImage != nil {
            let iconRect = NSRect(
                x: cursorX,
                y: round((capsuleHeight - iconSize.height) / 2),
                width: ceil(iconSize.width),
                height: iconSize.height
            )
            iconView.frame = iconRect
            cursorX += ceil(iconSize.width) + iconSpacing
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
        let originY = round(visible.maxY - panelSize.height - 20)
        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    private func animateEntrance(panel: NSPanel) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.08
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
}
