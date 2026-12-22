import AppKit
import Core
import CoreGraphics

@MainActor
enum MinimalTheme {
    static let height: CGFloat = 34
    static let horizontalPadding: CGFloat = 16
    static let minimumWidth: CGFloat = 60

    static func text(for state: HUDVisualState) -> String {
        switch state {
        case .korean: return "한"
        case .english: return "A"
        case .other(let badge): return badge
        case .capsLock: return "대문자 잠금"
        case .capsUnlock: return "대문자 해제"
        }
    }

    static func font(for state: HUDVisualState) -> NSFont {
        switch state {
        case .korean, .english, .other:
            return HUDFonts.system(size: 15, weight: .semibold)
        case .capsLock, .capsUnlock:
            return HUDFonts.system(size: 13, weight: .medium)
        }
    }

    static func symbolName(for state: HUDVisualState) -> String? {
        switch state {
        case .capsLock: return "capslock.fill"
        case .capsUnlock: return "capslock"
        case .korean, .english, .other: return nil
        }
    }

    static func symbolSize(for state: HUDVisualState) -> CGSize {
        guard let name = symbolName(for: state) else { return .zero }
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            return image.size
        }
        return .zero
    }

    static func canvasSize(for state: HUDVisualState) -> CGSize {
        let textWidth = HUDDraw.textSize(text(for: state), font: font(for: state)).width
        let iconWidth = symbolSize(for: state).width
        let hasIcon = symbolName(for: state) != nil
        let contentWidth = ceil(textWidth) + (hasIcon ? ceil(iconWidth) + 6 : 0)
        let width = max(minimumWidth, horizontalPadding * 2 + contentWidth)
        return CGSize(width: width, height: height)
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let state = animation.state
        let drawFallback = animation.forceOpaqueFallback || animation.accentReducedTransparency

        if drawFallback {
            let fullRect = CGRect(origin: .zero, size: size)
            let capsule = HUDDraw.roundedRect(fullRect, radius: height / 2)
            let surface = animation.isDark ? HUDColor.hex("#242426") : HUDColor.hex("#F4F4F5")
            HUDDraw.fill(capsule, color: surface, in: cg)
            let borderColor = animation.isDark
                ? NSColor.white.withAlphaComponent(0.14)
                : NSColor.black.withAlphaComponent(0.08)
            let borderWidth = 1 / max(1, animation.backingScale)
            let borderRect = fullRect.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)
            let borderPath = HUDDraw.roundedRect(borderRect, radius: height / 2 - borderWidth / 2)
            HUDDraw.stroke(borderPath, color: borderColor, lineWidth: borderWidth, in: cg)
        }

        let labelColor: NSColor
        if drawFallback {
            labelColor = animation.isDark ? HUDColor.hex("#FFFFFF") : HUDColor.hex("#1D1D1F")
        } else {
            labelColor = .labelColor
        }

        let textFont = font(for: state)
        let textWidth = ceil(HUDDraw.textSize(text(for: state), font: textFont).width)
        let symbolName = symbolName(for: state)
        let iconSize = symbolSize(for: state)
        let iconWidth = ceil(iconSize.width)
        let hasIcon = symbolName != nil && iconSize.width > 0
        let contentWidth = iconWidth + (hasIcon ? 6 : 0) + textWidth
        var cursorX = round((size.width - contentWidth) / 2)

        if let symbolName, hasIcon {
            let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [labelColor]))
            if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                let rect = CGRect(
                    x: cursorX,
                    y: round((size.height - iconSize.height) / 2),
                    width: iconWidth,
                    height: iconSize.height
                )
                NSGraphicsContext.saveGraphicsState()
                let needsContext = NSGraphicsContext.current?.cgContext !== cg
                if needsContext {
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
                }
                image.draw(
                    in: rect,
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0,
                    respectFlipped: true,
                    hints: nil
                )
                NSGraphicsContext.restoreGraphicsState()
            }
            cursorX += iconWidth + 6
        }

        let textSize = HUDDraw.textSize(text(for: state), font: textFont)
        let textY = round((size.height - textSize.height) / 2)
        HUDDraw.drawText(
            text(for: state),
            font: textFont,
            color: labelColor,
            at: CGPoint(x: cursorX, y: textY),
            in: cg
        )
    }
}
