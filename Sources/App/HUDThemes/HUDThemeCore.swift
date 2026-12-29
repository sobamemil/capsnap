import AppKit
import Core
import CoreGraphics
import Foundation
import SwiftUI

enum HUDVisualState: Equatable {
    case korean
    case english
    case capsLock
    case capsUnlock
    case other(String)

    var isLocked: Bool {
        self == .capsLock
    }

    var isCapsUnlock: Bool {
        self == .capsUnlock
    }

    var isLanguage: Bool {
        switch self {
        case .korean, .english, .other:
            return true
        case .capsLock, .capsUnlock:
            return false
        }
    }
}

struct HUDThemeAnimation {
    var state: HUDVisualState
    var previousState: HUDVisualState?
    var stateElapsedMs: Double
    var visibleElapsedMs: Double
    var reduceMotion: Bool
    var isDark: Bool
    var backingScale: CGFloat = 2
    var accentReducedTransparency: Bool = false
    var forceOpaqueFallback: Bool = false
    var isCapsUnlockTransition: Bool = false

    // Notch-attached dynamic geometry
    var notchLayout: NotchAttachmentLayout = .fallback

    // Mechanical switcher continuity
    var mechanicalStartX: CGFloat?

    // Mochi keycap squish continuity
    var mochiStartScaleX: CGFloat = 1
    var mochiStartScaleY: CGFloat = 1
    var mochiAtMaxSquish: Bool = false

    // Postage stamp continuity
    var stampAngleDegrees: Double = -2.5
    var stampStartScale: CGFloat = 1.08
    var stampStartYOffset: CGFloat = -6
    var stampStartPointAlpha: CGFloat = 0.6
    var stampIsFirstState: Bool = true

    // Shiba jump timing (relative to visibleElapsedMs)
    var shibaJumpStartMs: Double = 0

    // Cat fold/reopen timing (relative to visibleElapsedMs)
    var catFoldStartMs: Double = 1_100
    var catReopenFromHeight: CGFloat?
    var catReopenFromYOffset: CGFloat?

    // Split-flap rapid re-entry
    var splitFlapRapidReentry: Bool = false

    var stateProgress: Double {
        reduceMotion ? 1 : stateElapsedMs
    }
}

@MainActor
enum HUDColor {
    static func hex(_ value: String, alpha: CGFloat = 1) -> NSColor {
        let cleaned = value.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var number: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&number)
        let r = CGFloat((number >> 16) & 0xFF) / 255.0
        let g = CGFloat((number >> 8) & 0xFF) / 255.0
        let b = CGFloat(number & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    static let ink = hex("#231F20")
    static let shibaOutline = hex("#4A2E1E")
    static let shibaTan = hex("#D99452")
    static let shibaShade = hex("#C27B3B")
    static let shibaCream = hex("#FFF6E5")
    static let shibaEye = hex("#261B16")
    static let shibaPink = hex("#F4A0A8")
    static let shibaBlush = hex("#F28D97")
    static let shibaDarkPink = hex("#D15B47")
    static let shibaGold = hex("#F6C851")
}

@MainActor
enum HUDMotion {
    static func clamp(_ value: Double, _ lower: Double = 0, _ upper: Double = 1) -> Double {
        min(max(value, lower), upper)
    }

    static func clamp(_ value: CGFloat, _ lower: CGFloat = 0, _ upper: CGFloat = 1) -> CGFloat {
        min(max(value, lower), upper)
    }

    static func easeOut(_ t: Double) -> Double {
        let x = clamp(t)
        return 1 - pow(1 - x, 3)
    }

    static func easeOutQuad(_ t: Double) -> Double {
        let x = clamp(t)
        return 1 - (1 - x) * (1 - x)
    }

    static func easeIn(_ t: Double) -> Double {
        let x = clamp(t)
        return x * x
    }

    static func easeInOut(_ t: Double) -> Double {
        let x = clamp(t)
        if x < 0.5 { return 2 * x * x }
        return 1 - pow(-2 * x + 2, 2) / 2
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * clamp(t)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * clamp(t)
    }

    /// Piecewise keyframe interpolation. Times in milliseconds, values in arbitrary units.
    static func keyframes(_ ms: Double, _ times: [Double], _ values: [Double], easing: ((Double) -> Double)? = nil) -> Double {
        guard let firstTime = times.first, let firstValue = values.first else { return 0 }
        if ms <= firstTime { return firstValue }
        let ease = easing ?? HUDMotion.easeOut
        for index in 1..<times.count {
            if ms <= times[index] {
                let t0 = times[index - 1]
                let t1 = times[index]
                let v0 = values[index - 1]
                let v1 = values[index]
                let ratio = (ms - t0) / max(0.001, t1 - t0)
                return v0 + (v1 - v0) * ease(ratio)
            }
        }
        return values.last ?? firstValue
    }
}

@MainActor
enum HUDFonts {
    static func system(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func rounded(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded),
              let font = NSFont(descriptor: descriptor, size: size) else {
            return base
        }
        return font
    }

    static func mono(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }
}

@MainActor
enum HUDDraw {
    static func roundedRect(_ rect: CGRect, radius: CGFloat, corners: CACornerMask? = nil) -> CGPath {
        if let corners {
            let path = CGMutablePath()
            let r = min(radius, min(rect.width, rect.height) / 2)
            let topLeft = corners.contains(.layerMinXMinYCorner)
            let topRight = corners.contains(.layerMaxXMinYCorner)
            let bottomLeft = corners.contains(.layerMinXMaxYCorner)
            let bottomRight = corners.contains(.layerMaxXMaxYCorner)

            let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
            path.move(to: CGPoint(x: minX + (topLeft ? r : 0), y: minY))
            path.addLine(to: CGPoint(x: maxX - (topRight ? r : 0), y: minY))
            if topRight {
                path.addArc(center: CGPoint(x: maxX - r, y: minY + r), radius: r, startAngle: -.pi / 2, endAngle: 0, clockwise: false)
            }
            path.addLine(to: CGPoint(x: maxX, y: maxY - (bottomRight ? r : 0)))
            if bottomRight {
                path.addArc(center: CGPoint(x: maxX - r, y: maxY - r), radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false)
            }
            path.addLine(to: CGPoint(x: minX + (bottomLeft ? r : 0), y: maxY))
            if bottomLeft {
                path.addArc(center: CGPoint(x: minX + r, y: maxY - r), radius: r, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
            }
            path.addLine(to: CGPoint(x: minX, y: minY + (topLeft ? r : 0)))
            if topLeft {
                path.addArc(center: CGPoint(x: minX + r, y: minY + r), radius: r, startAngle: .pi, endAngle: .pi * 1.5, clockwise: false)
            }
            path.closeSubpath()
            return path
        }
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Native Apple continuous-curvature bottom-rounded rectangle (`cornerCurve = .continuous`)
    /// matching MacBook hardware notch curvature.
    static func continuousBottomRoundedRect(_ rect: CGRect, bottomRadius: CGFloat) -> CGPath {
        let clamped = max(0, min(bottomRadius, min(rect.width / 2, rect.height)))
        return UnevenRoundedRectangle(
            topLeadingRadius: 0,
            bottomLeadingRadius: clamped,
            bottomTrailingRadius: clamped,
            topTrailingRadius: 0,
            style: .continuous
        )
        .path(in: rect)
        .cgPath
    }

    static func fill(_ path: CGPath, color: NSColor, in cg: CGContext) {
        cg.saveGState()
        cg.addPath(path)
        cg.setFillColor(color.cgColor)
        cg.fillPath()
        cg.restoreGState()
    }

    static func fill(_ rect: CGRect, color: NSColor, in cg: CGContext) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.fill(rect)
        cg.restoreGState()
    }

    static func stroke(_ path: CGPath, color: NSColor, lineWidth: CGFloat, in cg: CGContext) {
        cg.saveGState()
        cg.addPath(path)
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(lineWidth)
        cg.setLineJoin(.round)
        cg.setLineCap(.round)
        cg.strokePath()
        cg.restoreGState()
    }

    static func fillCircle(center: CGPoint, radius: CGFloat, color: NSColor, in cg: CGContext) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        cg.restoreGState()
    }

    static func fillEllipse(_ rect: CGRect, color: NSColor, in cg: CGContext) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.fillEllipse(in: rect)
        cg.restoreGState()
    }

    static func attributes(font: NSFont, color: NSColor, kern: CGFloat = 0) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: color,
            .kern: kern,
        ]
    }

    static func textSize(_ text: String, font: NSFont, kern: CGFloat = 0) -> CGSize {
        let attr = NSAttributedString(string: text, attributes: attributes(font: font, color: .black, kern: kern))
        let size = attr.size()
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    static func drawText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        at point: CGPoint,
        in cg: CGContext
    ) {
        guard !text.isEmpty else { return }
        let attr = NSAttributedString(string: text, attributes: attributes(font: font, color: color, kern: kern))
        drawAttributed(attr, at: point, in: cg)
    }

    static func drawTextCenter(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        center: CGPoint,
        in cg: CGContext
    ) {
        let size = textSize(text, font: font, kern: kern)
        drawText(text, font: font, color: color, kern: kern, at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), in: cg)
    }

    static func drawTextBaselineCenter(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        centerX: CGFloat,
        baselineY: CGFloat,
        in cg: CGContext
    ) {
        let size = textSize(text, font: font, kern: kern)
        let originY = baselineY - font.ascender
        drawText(text, font: font, color: color, kern: kern, at: CGPoint(x: centerX - size.width / 2, y: originY), in: cg)
    }

    static func drawTextBaselineRight(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        rightX: CGFloat,
        baselineY: CGFloat,
        in cg: CGContext
    ) {
        let size = textSize(text, font: font, kern: kern)
        let originY = baselineY - font.ascender
        drawText(text, font: font, color: color, kern: kern, at: CGPoint(x: rightX - size.width, y: originY), in: cg)
    }

    static func drawTextBaselineLeft(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        leftX: CGFloat,
        baselineY: CGFloat,
        in cg: CGContext
    ) {
        let originY = baselineY - font.ascender
        drawText(text, font: font, color: color, kern: kern, at: CGPoint(x: leftX, y: originY), in: cg)
    }

    static func drawTextCenterTop(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        centerX: CGFloat,
        topY: CGFloat,
        in cg: CGContext
    ) {
        let size = textSize(text, font: font, kern: kern)
        drawText(text, font: font, color: color, kern: kern, at: CGPoint(x: centerX - size.width / 2, y: topY), in: cg)
    }

    static func drawTextRightTop(
        _ text: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        rightX: CGFloat,
        topY: CGFloat,
        in cg: CGContext
    ) {
        let size = textSize(text, font: font, kern: kern)
        drawText(text, font: font, color: color, kern: kern, at: CGPoint(x: rightX - size.width, y: topY), in: cg)
    }

    private static func drawAttributed(_ attr: NSAttributedString, at point: CGPoint, in cg: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        let needsContext = NSGraphicsContext.current?.cgContext !== cg
        if needsContext {
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        }
        attr.draw(at: point)
        if needsContext {
            NSGraphicsContext.restoreGraphicsState()
        } else {
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Applies a soft single shadow, runs `body`, then clears the shadow.
    static func withShadow(
        in cg: CGContext,
        offset: CGSize,
        blur: CGFloat,
        color: NSColor,
        body: () -> Void
    ) {
        cg.saveGState()
        cg.setShadow(offset: offset, blur: blur, color: color.cgColor)
        body()
        cg.restoreGState()
    }

    static func withClip(_ path: CGPath, in cg: CGContext, body: () -> Void) {
        cg.saveGState()
        cg.addPath(path)
        cg.clip()
        body()
        cg.restoreGState()
    }

    static func withClip(rect: CGRect, in cg: CGContext, body: () -> Void) {
        cg.saveGState()
        cg.clip(to: rect)
        body()
        cg.restoreGState()
    }
}
