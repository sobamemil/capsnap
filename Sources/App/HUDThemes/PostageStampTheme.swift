import AppKit
import CoreGraphics

@MainActor
enum PostageStampTheme {
    static let artSize = CGSize(width: 82, height: 92)
    static let artOrigin = CGPoint(x: 12, y: 12)
    static let canvasSize = CGSize(width: 106, height: 12 + 92 + 24)
    static let bottomGap: CGFloat = 24
    static let bodyRect = CGRect(origin: artOrigin, size: artSize)
    static let scale: CGFloat = 82.0 / 102.0

    struct Palette {
        let paper: NSColor
        let ink: NSColor
        let point: NSColor
        let topText: String
        let bottomText: String
        let circleFillAlpha: CGFloat
    }

    static func palette(for state: HUDVisualState) -> Palette {
        switch state {
        case .korean:
            return Palette(
                paper: HUDColor.hex("#FDFBF5"),
                ink: HUDColor.hex("#2D456B"),
                point: HUDColor.hex("#E37874"),
                topText: "CAPSNAP · KR",
                bottomText: "KOREAN",
                circleFillAlpha: 0.04
            )
        case .english:
            return Palette(
                paper: HUDColor.hex("#FDFBF5"),
                ink: HUDColor.hex("#2E5E50"),
                point: HUDColor.hex("#D99B38"),
                topText: "CAPSNAP · EN",
                bottomText: "ENGLISH",
                circleFillAlpha: 0.045
            )
        default:
            return Palette(
                paper: HUDColor.hex("#FFF5E4"),
                ink: HUDColor.hex("#C84B31"),
                point: HUDColor.hex("#D99B38"),
                topText: "CAPSNAP · CAPS",
                bottomText: "CAPS LOCK",
                circleFillAlpha: 0.055
            )
        }
    }

    static func pressState(elapsedMs: Double) -> (scale: CGFloat, yOffset: CGFloat, pointAlpha: CGFloat) {
        let s = HUDMotion.keyframes(elapsedMs, [0, 65, 130], [1.08, 0.97, 1.0])
        let y = HUDMotion.keyframes(elapsedMs, [0, 65, 130], [-6, 1, 0])
        let a = HUDMotion.keyframes(elapsedMs, [0, 65, 130], [0.60, 1.0, 1.0])
        return (CGFloat(s), CGFloat(y), CGFloat(a))
    }

    private static func paperPath() -> CGPath {
        let outer = HUDDraw.roundedRect(CGRect(x: 3, y: 3, width: 96, height: 108), radius: 1.5)
        let combined = CGMutablePath()
        combined.addPath(outer)
        let holeRadius: CGFloat = 3.1
        for i in 0...7 {
            let x = 9 + 12 * CGFloat(i)
            combined.addEllipse(in: CGRect(x: x - holeRadius, y: 3 - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            combined.addEllipse(in: CGRect(x: x - holeRadius, y: 111 - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
        }
        for i in 0...8 {
            let y = 9 + 12 * CGFloat(i)
            combined.addEllipse(in: CGRect(x: 3 - holeRadius, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            combined.addEllipse(in: CGRect(x: 99 - holeRadius, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
        }
        return combined
    }

    /// Fills the paper with perforations clipped to the paper bounds so no
    /// perforation half-circles can protrude outside the stamp.
    private static func fillPaper(_ cg: CGContext, color: NSColor) {
        cg.saveGState()
        cg.addPath(HUDDraw.roundedRect(CGRect(x: 3, y: 3, width: 96, height: 108), radius: 1.5))
        cg.clip()
        cg.addPath(paperPath())
        cg.setFillColor(color.cgColor)
        cg.fillPath(using: .evenOdd)
        cg.restoreGState()
    }

    private static func drawHeart(center: CGPoint, size: CGSize, color: NSColor, in cg: CGContext) {
        let w = size.width, h = size.height
        let x = center.x, y = center.y
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x, y: y + h * 0.45))
        p.addCurve(to: CGPoint(x: x - w / 2, y: y - h * 0.1), control1: CGPoint(x: x - w * 0.2, y: y + h * 0.2), control2: CGPoint(x: x - w / 2, y: y + h * 0.1))
        p.addCurve(to: CGPoint(x: x, y: y - h * 0.15), control1: CGPoint(x: x - w / 2, y: y - h / 2), control2: CGPoint(x: x - w * 0.15, y: y - h / 2))
        p.addCurve(to: CGPoint(x: x + w / 2, y: y - h * 0.1), control1: CGPoint(x: x + w * 0.15, y: y - h / 2), control2: CGPoint(x: x + w / 2, y: y - h / 2))
        p.addCurve(to: CGPoint(x: x, y: y + h * 0.45), control1: CGPoint(x: x + w / 2, y: y + h * 0.1), control2: CGPoint(x: x + w * 0.2, y: y + h * 0.2))
        p.closeSubpath()
        HUDDraw.fill(p, color: color, in: cg)
    }

    private static func drawFourPointStar(center: CGPoint, width: CGFloat, height: CGFloat, color: NSColor, in cg: CGContext) {
        let x = center.x, y = center.y
        let w = width / 2, h = height / 2
        let innerW = w * 0.28, innerH = h * 0.28
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x, y: y - h))
        p.addLine(to: CGPoint(x: x + innerW, y: y - innerH))
        p.addLine(to: CGPoint(x: x + w, y: y))
        p.addLine(to: CGPoint(x: x + innerW, y: y + innerH))
        p.addLine(to: CGPoint(x: x, y: y + h))
        p.addLine(to: CGPoint(x: x - innerW, y: y + innerH))
        p.addLine(to: CGPoint(x: x - w, y: y))
        p.addLine(to: CGPoint(x: x - innerW, y: y - innerH))
        p.closeSubpath()
        HUDDraw.fill(p, color: color, in: cg)
    }

    private static func drawSmallStar(center: CGPoint, width: CGFloat, height: CGFloat, color: NSColor, in cg: CGContext) {
        let x = center.x, y = center.y
        let rx = width / 2, ry = height / 2
        let p = CGMutablePath()
        for index in 0..<10 {
            let angle = -CGFloat.pi / 2 + CGFloat(index) * .pi / 5
            let r: CGFloat = index % 2 == 0 ? 1 : 0.42
            let point = CGPoint(x: x + cos(angle) * rx * r, y: y + sin(angle) * ry * r)
            if index == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        HUDDraw.fill(p, color: color, in: cg)
    }

    private static func drawArtwork(cg: CGContext, state: HUDVisualState, pointAlpha: CGFloat) {
        let colors = palette(for: state)
        let locked = state.isLocked
        let ink = colors.ink

        // Paper with transparent perforations
        fillPaper(cg, color: colors.paper)

        // Ink borders
        HUDDraw.stroke(HUDDraw.roundedRect(CGRect(x: 11.5, y: 11.5, width: 79, height: 91), radius: 2), color: ink, lineWidth: 1.15, in: cg)
        HUDDraw.stroke(HUDDraw.roundedRect(CGRect(x: 14, y: 14, width: 74, height: 86), radius: 1), color: ink.withAlphaComponent(0.45), lineWidth: 0.5, in: cg)

        // Top text
        let topSize: CGFloat = locked ? 5.6 : 6.1
        let topFont = HUDFonts.mono(size: topSize, weight: .bold)
        HUDDraw.drawTextBaselineCenter(colors.topText, font: topFont, color: ink, kern: topSize * 0.08, centerX: 51, baselineY: 24.5, in: cg)

        // Divider line
        let divider = CGMutablePath()
        divider.move(to: CGPoint(x: 21, y: 28.5))
        divider.addLine(to: CGPoint(x: 81, y: 28.5))
        HUDDraw.stroke(divider, color: ink.withAlphaComponent(0.35), lineWidth: 0.65, in: cg)

        // Center circle
        let circleRect = CGRect(x: 51 - 23, y: 58 - 23, width: 46, height: 46)
        HUDDraw.fillEllipse(circleRect, color: ink.withAlphaComponent(colors.circleFillAlpha), in: cg)
        let circlePath = CGPath(ellipseIn: circleRect, transform: nil)
        cg.saveGState()
        cg.addPath(circlePath)
        cg.setStrokeColor(ink.withAlphaComponent(0.55).cgColor)
        cg.setLineWidth(0.85)
        if locked {
            cg.strokePath()
        } else {
            cg.setLineDash(phase: 0, lengths: [2.2, 2.2])
            cg.strokePath()
        }
        cg.restoreGState()

        // Main glyph
        if locked {
            let lockFont = HUDFonts.system(size: 17, weight: .heavy)
            let aFont = HUDFonts.rounded(size: 25, weight: .heavy)
            let lockSize = HUDDraw.textSize("⇪", font: lockFont)
            let aSize = HUDDraw.textSize("A", font: aFont)
            let gap: CGFloat = 2
            let startX = 50.5 - (lockSize.width + gap + aSize.width) / 2
            HUDDraw.drawTextBaselineLeft("⇪", font: lockFont, color: ink, leftX: startX, baselineY: 66, in: cg)
            HUDDraw.drawTextBaselineLeft("A", font: aFont, color: ink, leftX: startX + lockSize.width + gap, baselineY: 67.5, in: cg)
        } else if state == .korean {
            let font = HUDFonts.rounded(size: 34, weight: .heavy)
            HUDDraw.drawTextBaselineCenter("한", font: font, color: ink, centerX: 51, baselineY: 69.5, in: cg)
        } else {
            let font = HUDFonts.rounded(size: 36, weight: .heavy)
            HUDDraw.drawTextBaselineCenter("A", font: font, color: ink, centerX: 51, baselineY: 70, in: cg)
        }

        // Bottom text or seal
        if locked {
            cg.saveGState()
            cg.translateBy(x: 51, y: 91)
            cg.rotate(by: -3 * .pi / 180)
            let sealRect = CGRect(x: -31, y: -5.8, width: 62, height: 11.4)
            HUDDraw.fill(HUDDraw.roundedRect(sealRect, radius: 1.8), color: ink, in: cg)
            let sealFont = HUDFonts.mono(size: 6.4, weight: .bold)
            HUDDraw.drawTextBaselineCenter(colors.bottomText, font: sealFont, color: colors.paper, kern: 6.4 * 0.10, centerX: 0, baselineY: 2.3, in: cg)
            cg.restoreGState()
        } else {
            let bottomFont = HUDFonts.mono(size: 6.2, weight: .semibold)
            HUDDraw.drawTextBaselineCenter(colors.bottomText, font: bottomFont, color: ink.withAlphaComponent(0.72), kern: 6.2 * 0.14, centerX: 51, baselineY: 93.2, in: cg)
        }

        // Postmark waves
        for baseY in [CGFloat(71), 75.2, 79.4] {
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: 70, y: baseY))
            wave.addQuadCurve(to: CGPoint(x: 80, y: baseY), control: CGPoint(x: 75, y: baseY - 2.2))
            wave.addQuadCurve(to: CGPoint(x: 90, y: baseY), control: CGPoint(x: 85, y: baseY + 2.2))
            HUDDraw.stroke(wave, color: ink.withAlphaComponent(0.25), lineWidth: 0.8, in: cg)
        }

        // State-specific point decorations
        let pointColor = colors.point.withAlphaComponent(colors.point.alphaComponent * pointAlpha)
        switch state {
        case .korean:
            drawHeart(center: CGPoint(x: 75, y: 39.5), size: CGSize(width: 9, height: 7.6), color: pointColor, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 24, y: 40), radius: 1.5, color: ink.withAlphaComponent(0.35 * pointAlpha), in: cg)
        case .english:
            drawFourPointStar(center: CGPoint(x: 74.5, y: 40), width: 10.6, height: 11, color: pointColor, in: cg)
            let diamond = CGMutablePath()
            diamond.move(to: CGPoint(x: 24.5, y: 37))
            diamond.addLine(to: CGPoint(x: 26, y: 39.5))
            diamond.addLine(to: CGPoint(x: 24.5, y: 42))
            diamond.addLine(to: CGPoint(x: 23, y: 39.5))
            diamond.closeSubpath()
            HUDDraw.fill(diamond, color: ink.withAlphaComponent(0.32 * pointAlpha), in: cg)
        default:
            drawSmallStar(center: CGPoint(x: 75.5, y: 38.2), width: 9, height: 9.4, color: pointColor, in: cg)
            drawSmallStar(center: CGPoint(x: 25.5, y: 39.2), width: 5.8, height: 6, color: ink.withAlphaComponent(0.65 * pointAlpha), in: cg)
        }
    }

    static func renderedAngleDegrees(for animation: HUDThemeAnimation) -> Double {
        if animation.state == .english && animation.stampIsFirstState {
            return 2.2
        }
        return animation.stampAngleDegrees
    }

    static func nextAngleDegrees(after animation: HUDThemeAnimation) -> Double {
        renderedAngleDegrees(for: animation) == 2.2 ? -2.5 : 2.2
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let state = animation.state
        let colors = palette(for: state)
        let elapsed = animation.stateElapsedMs

        let (targetScale, targetY, targetAlpha) = pressState(elapsedMs: elapsed)
        var s = targetScale, y = targetY, a = targetAlpha
        if !animation.reduceMotion && !animation.stampIsFirstState {
            let blend = CGFloat(HUDMotion.easeOut(HUDMotion.clamp(elapsed / 55.0)))
            s = animation.stampStartScale + (targetScale - animation.stampStartScale) * blend
            y = animation.stampStartYOffset + (targetY - animation.stampStartYOffset) * blend
            a = animation.stampStartPointAlpha + (targetAlpha - animation.stampStartPointAlpha) * blend
        }
        if animation.reduceMotion {
            s = 1; y = 0; a = 1
        }

        let angleDegrees = renderedAngleDegrees(for: animation)
        let baseRotation = angleDegrees * .pi / 180

        // The transform anchor in panel coords corresponds to design point (51, 57)
        let anchorX = artOrigin.x + 51 * scale
        let anchorY = artOrigin.y + (92 - 114 * scale) / 2 + 57 * scale

        // Art canvas bounds
        let artRect = CGRect(origin: artOrigin, size: artSize)

        cg.saveGState()
        cg.clip(to: CGRect(x: 0, y: 0, width: size.width, height: size.height))

        // Shadow drawn on a translated copy of the paper
        cg.saveGState()
        cg.translateBy(x: anchorX, y: anchorY + y)
        cg.rotate(by: baseRotation)
        cg.scaleBy(x: s, y: s)
        cg.translateBy(x: -anchorX, y: -anchorY)
        cg.translateBy(x: artOrigin.x, y: artOrigin.y + (92 - 114 * scale) / 2)
        cg.scaleBy(x: scale, y: scale)
        cg.setShadow(offset: CGSize(width: 0, height: 5 / (scale * s)), blur: 10 / (scale * s), color: HUDColor.hex("#2C2623").withAlphaComponent(0.12).cgColor)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        fillPaper(cg, color: colors.paper)
        cg.endTransparencyLayer()
        cg.restoreGState()

        // Main artwork with press transform
        cg.saveGState()
        cg.translateBy(x: anchorX, y: anchorY + y)
        cg.rotate(by: baseRotation)
        cg.scaleBy(x: s, y: s)
        cg.translateBy(x: -anchorX, y: -anchorY)
        cg.translateBy(x: artOrigin.x, y: artOrigin.y + (92 - 114 * scale) / 2)
        cg.scaleBy(x: scale, y: scale)
        drawArtwork(cg: cg, state: state, pointAlpha: a)
        cg.restoreGState()

        cg.restoreGState()
        _ = artRect
    }
}
