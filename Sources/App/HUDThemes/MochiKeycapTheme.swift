import AppKit
import CoreGraphics

@MainActor
enum MochiKeycapTheme {
    static let canvasSize = CGSize(width: 78, height: 78)
    static let bottomGap: CGFloat = 24
    static let scale: CGFloat = 0.78

    struct Palette {
        let top: NSColor
        let bottom: NSColor
        let stroke: NSColor
        let text: NSColor
        let face: NSColor
        let blush: NSColor
    }

    static func palette(for state: HUDVisualState) -> Palette {
        switch state {
        case .korean:
            return Palette(
                top: HUDColor.hex("#FFF9F0"),
                bottom: HUDColor.hex("#EAE0D0"),
                stroke: HUDColor.hex("#D9CEBE"),
                text: HUDColor.hex("#322A26"),
                face: HUDColor.hex("#352C28"),
                blush: HUDColor.hex("#F8B8BC").withAlphaComponent(0.82)
            )
        case .english:
            return Palette(
                top: HUDColor.hex("#EFF7F1"),
                bottom: HUDColor.hex("#D4E6DA"),
                stroke: HUDColor.hex("#C2D9CA"),
                text: HUDColor.hex("#26332C"),
                face: HUDColor.hex("#26332C"),
                blush: HUDColor.hex("#F5C4A8").withAlphaComponent(0.86)
            )
        default:
            return Palette(
                top: HUDColor.hex("#FFF2D9"),
                bottom: HUDColor.hex("#EBD4A8"),
                stroke: HUDColor.hex("#DFC390"),
                text: HUDColor.hex("#5A3613"),
                face: HUDColor.hex("#4A2D14"),
                blush: HUDColor.hex("#F2929A").withAlphaComponent(0.86)
            )
        }
    }

    static func squishScale(for animation: HUDThemeAnimation) -> (CGFloat, CGFloat) {
        if animation.reduceMotion { return (1, 1) }
        let t = animation.stateElapsedMs
        var effectiveTime = t
        if animation.mochiAtMaxSquish {
            effectiveTime = 45 + max(0, t * 0.65)
        }
        let maxFitScaleX = (canvasSize.width / scale / 2) / (46 + 0.75)
        let kx = min(
            HUDMotion.keyframes(effectiveTime, [0, 45, 110, 170], [1, 1.10, 0.98, 1]),
            Double(maxFitScaleX)
        )
        let ky = HUDMotion.keyframes(effectiveTime, [0, 45, 110, 170], [1, 0.86, 1.035, 1])
        let startX = Double(animation.mochiStartScaleX)
        let startY = Double(animation.mochiStartScaleY)
        if startX != 1 || startY != 1 {
            let blend = HUDMotion.easeOut(HUDMotion.clamp(t / 70.0))
            let x = startX + (kx - startX) * blend
            let y = startY + (ky - startY) * blend
            return (min(CGFloat(x), maxFitScaleX), CGFloat(y))
        }
        return (CGFloat(kx), CGFloat(ky))
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let state = animation.state
        let colors = palette(for: state)
        let (sx, sy) = squishScale(for: animation)

        cg.saveGState()
        cg.scaleBy(x: scale, y: scale)

        // Squish anchored at (50, 96)
        cg.translateBy(x: 50, y: 96)
        cg.scaleBy(x: sx, y: sy)
        cg.translateBy(x: -50, y: -96)

        let lowerRect = CGRect(x: 4, y: 10, width: 92, height: 86)
        let topRect = CGRect(x: 4, y: 4, width: 92, height: 86)
        let lowerPath = HUDDraw.roundedRect(lowerRect, radius: 22)
        let topPath = HUDDraw.roundedRect(topRect, radius: 22)

        HUDDraw.fill(lowerPath, color: colors.bottom, in: cg)
        HUDDraw.stroke(lowerPath, color: colors.stroke, lineWidth: 1.5, in: cg)

        // Single shadow in panel pt converted to design units
        HUDDraw.withShadow(
            in: cg,
            offset: CGSize(width: 0, height: 6 / scale),
            blur: 12 / scale,
            color: HUDColor.hex("#2D2620").withAlphaComponent(0.11)
        ) {
            HUDDraw.fill(topPath, color: colors.top, in: cg)
        }
        HUDDraw.stroke(topPath, color: colors.stroke, lineWidth: 1.5, in: cg)

        // Glyphs
        switch state {
        case .korean:
            let font = HUDFonts.rounded(size: 37, weight: .bold)
            HUDDraw.drawTextBaselineCenter("한", font: font, color: colors.text, centerX: 50, baselineY: 49, in: cg)
        case .english:
            let font = HUDFonts.rounded(size: 38, weight: .bold)
            HUDDraw.drawTextBaselineCenter("A", font: font, color: colors.text, centerX: 50, baselineY: 49, in: cg)
        default:
            let font = HUDFonts.rounded(size: 38, weight: .bold)
            HUDDraw.drawTextBaselineCenter("A", font: font, color: colors.text, centerX: 50, baselineY: 50, in: cg)
            let lockFont = HUDFonts.system(size: 13.5, weight: .bold)
            HUDDraw.drawTextCenter("⇪", font: lockFont, color: HUDColor.hex("#B56A1E"), center: CGPoint(x: 77, y: 24), in: cg)
        }

        // Face
        switch state {
        case .korean:
            let face = colors.face
            HUDDraw.fillEllipse(CGRect(x: 29 - 6.2, y: 71.5 - 3.4, width: 12.4, height: 6.8), color: colors.blush, in: cg)
            HUDDraw.fillEllipse(CGRect(x: 71 - 6.2, y: 71.5 - 3.4, width: 12.4, height: 6.8), color: colors.blush, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 36.5, y: 67.5), radius: 2.6, color: face, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 63.5, y: 67.5), radius: 2.6, color: face, in: cg)
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: 46, y: 70.8))
            smile.addQuadCurve(to: CGPoint(x: 54, y: 70.8), control: CGPoint(x: 50, y: 75.2))
            HUDDraw.stroke(smile, color: face, lineWidth: 2.1, in: cg)
        case .english:
            let face = colors.face
            HUDDraw.fillEllipse(CGRect(x: 29 - 6.2, y: 71.5 - 3.4, width: 12.4, height: 6.8), color: colors.blush, in: cg)
            HUDDraw.fillEllipse(CGRect(x: 71 - 6.2, y: 71.5 - 3.4, width: 12.4, height: 6.8), color: colors.blush, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 36.5, y: 67.5), radius: 2.6, color: face, in: cg)
            let wink = CGMutablePath()
            wink.move(to: CGPoint(x: 59.2, y: 68.2))
            wink.addQuadCurve(to: CGPoint(x: 67.8, y: 68.2), control: CGPoint(x: 63.5, y: 63.6))
            HUDDraw.stroke(wink, color: face, lineWidth: 2.3, in: cg)
            let mouth = CGMutablePath()
            mouth.move(to: CGPoint(x: 46.5, y: 70.8))
            mouth.addQuadCurve(to: CGPoint(x: 53.5, y: 70.8), control: CGPoint(x: 50, y: 74.6))
            HUDDraw.stroke(mouth, color: face, lineWidth: 2, in: cg)
        default:
            let face = colors.face
            HUDDraw.fillEllipse(CGRect(x: 28 - 6.8, y: 71.6 - 3.7, width: 13.6, height: 7.4), color: colors.blush, in: cg)
            HUDDraw.fillEllipse(CGRect(x: 72 - 6.8, y: 71.6 - 3.7, width: 13.6, height: 7.4), color: colors.blush, in: cg)
            for cx in [36.2, 63.8] {
                HUDDraw.fillCircle(center: CGPoint(x: cx, y: 67), radius: 3.2, color: face, in: cg)
            }
            HUDDraw.fillCircle(center: CGPoint(x: 37.2, y: 65.7), radius: 1.15, color: .white, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 35.1, y: 68.0), radius: 0.55, color: NSColor.white.withAlphaComponent(0.85), in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 64.8, y: 65.7), radius: 1.15, color: .white, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 62.7, y: 68.0), radius: 0.55, color: NSColor.white.withAlphaComponent(0.85), in: cg)
            let mouth = CGMutablePath()
            mouth.move(to: CGPoint(x: 46.4, y: 69.3))
            mouth.addLine(to: CGPoint(x: 53.6, y: 69.3))
            mouth.addQuadCurve(to: CGPoint(x: 46.4, y: 69.3), control: CGPoint(x: 50, y: 76.3))
            mouth.closeSubpath()
            HUDDraw.fill(mouth, color: HUDColor.hex("#E58D8A"), in: cg)
            HUDDraw.stroke(mouth, color: HUDColor.hex("#E58D8A"), lineWidth: 1.4, in: cg)
        }

        cg.restoreGState()
    }
}
