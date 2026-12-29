import AppKit
import CoreGraphics

@MainActor
enum NotchMochiCatTheme {
    private static let faceColor = HUDColor.hex("#FFFDF9")

    private static func ellipse(_ rect: CGRect) -> CGPath {
        CGPath(ellipseIn: rect, transform: nil)
    }

    private static func path(_ builder: (CGMutablePath) -> Void) -> CGPath {
        let p = CGMutablePath()
        builder(p)
        return p
    }

    private static func strokePath(_ path: CGPath, color: NSColor, width: CGFloat, in cg: CGContext) {
        HUDDraw.stroke(path, color: color, lineWidth: width, in: cg)
    }

    private static func drawPaw(center: CGPoint, jelly: NSColor, in cg: CGContext) {
        let pawRect = CGRect(x: center.x - 6.2, y: center.y - 4.5, width: 12.4, height: 9.0)
        HUDDraw.fillEllipse(pawRect, color: faceColor, in: cg)
        HUDDraw.stroke(ellipse(pawRect), color: HUDColor.hex("#CFC5BC"), lineWidth: 1.05, in: cg)
        for offset in [CGPoint(x: -2.3, y: -0.7), CGPoint(x: 2.3, y: -0.7), CGPoint(x: 0, y: -1.6)] {
            let p = CGPoint(x: center.x + offset.x, y: center.y + offset.y)
            HUDDraw.fillCircle(center: p, radius: 0.9, color: jelly, in: cg)
        }
        let jellyRect = CGRect(x: center.x - 0.85, y: center.y + 1.6 - 0.575, width: 1.7, height: 1.15)
        HUDDraw.fillEllipse(jellyRect, color: jelly, in: cg)
    }

    private static func drawFaceAndEars(rotationDegrees: CGFloat, in cg: CGContext) {
        cg.saveGState()
        if rotationDegrees != 0 {
            cg.translateBy(x: 28, y: 26)
            cg.rotate(by: rotationDegrees * .pi / 180)
            cg.translateBy(x: -28, y: -26)
        }

        // Inner ears
        let leftEar = path { p in
            p.move(to: CGPoint(x: 15.2, y: 15.2))
            p.addCurve(to: CGPoint(x: 17.5, y: 10.4), control1: CGPoint(x: 14.6, y: 12), control2: CGPoint(x: 15.8, y: 9.9))
            p.addCurve(to: CGPoint(x: 20.5, y: 14.2), control1: CGPoint(x: 19, y: 10.8), control2: CGPoint(x: 20.1, y: 12.8))
            p.closeSubpath()
        }
        let rightEar = path { p in
            p.move(to: CGPoint(x: 56 - 15.2, y: 15.2))
            p.addCurve(to: CGPoint(x: 56 - 17.5, y: 10.4), control1: CGPoint(x: 56 - 14.6, y: 12), control2: CGPoint(x: 56 - 15.8, y: 9.9))
            p.addCurve(to: CGPoint(x: 56 - 20.5, y: 14.2), control1: CGPoint(x: 56 - 19, y: 10.8), control2: CGPoint(x: 56 - 20.1, y: 12.8))
            p.closeSubpath()
        }
        // Face outline
        let face = path { p in
            p.move(to: CGPoint(x: 10, y: 38))
            p.addCurve(to: CGPoint(x: 12, y: 16), control1: CGPoint(x: 7, y: 31), control2: CGPoint(x: 8, y: 20))
            p.addCurve(to: CGPoint(x: 17, y: 7.5), control1: CGPoint(x: 11, y: 11), control2: CGPoint(x: 13.5, y: 6.5))
            p.addCurve(to: CGPoint(x: 22.5, y: 12.8), control1: CGPoint(x: 19.5, y: 8.2), control2: CGPoint(x: 21.5, y: 11.2))
            p.addCurve(to: CGPoint(x: 33.5, y: 12.8), control1: CGPoint(x: 26, y: 11.8), control2: CGPoint(x: 30, y: 11.8))
            p.addCurve(to: CGPoint(x: 39, y: 7.5), control1: CGPoint(x: 34.5, y: 11.2), control2: CGPoint(x: 36.5, y: 8.2))
            p.addCurve(to: CGPoint(x: 44, y: 16), control1: CGPoint(x: 42.5, y: 6.5), control2: CGPoint(x: 45, y: 11))
            p.addCurve(to: CGPoint(x: 46, y: 38), control1: CGPoint(x: 48, y: 20), control2: CGPoint(x: 49, y: 31))
            p.closeSubpath()
        }
        HUDDraw.fill(face, color: faceColor, in: cg)

        // Inner ears drawn after the face so pink stays visible.
        HUDDraw.fill(leftEar, color: HUDColor.hex("#F8C4C8"), in: cg)
        HUDDraw.fill(rightEar, color: HUDColor.hex("#F8C4C8"), in: cg)
        cg.restoreGState()
    }

    private static func drawCat(for state: HUDVisualState, originX: CGFloat, in cg: CGContext) {
        // Transform to 56x48 artwork space, aspect-fit into (originX,4,50,44)
        let scale = min(50.0 / 56.0, 44.0 / 48.0)
        let drawnW = 56 * scale
        let drawnH = 48 * scale
        cg.saveGState()
        cg.translateBy(x: originX + (50 - drawnW) / 2, y: 4 + (44 - drawnH) / 2)
        cg.scaleBy(x: scale, y: scale)

        let eyeColor = HUDColor.hex("#2A2220")
        let isA = state == .english
        let isLock = state.isLocked

        if !isLock {
            drawFaceAndEars(rotationDegrees: isA ? -5 : 0, in: cg)

            if isA {
                // Left eye normal
                HUDDraw.fillCircle(center: CGPoint(x: 20.4, y: 24.2), radius: 2.05, color: eyeColor, in: cg)
                HUDDraw.fillCircle(center: CGPoint(x: 21.0, y: 23.5), radius: 0.6, color: .white, in: cg)
                // Right eye winking arc
                let wink = path { p in
                    p.move(to: CGPoint(x: 32.4, y: 24.9))
                    p.addQuadCurve(to: CGPoint(x: 38.6, y: 24.9), control: CGPoint(x: 35.6, y: 21.6))
                }
                strokePath(wink, color: eyeColor, width: 1.8, in: cg)
                // Blush
                HUDDraw.fillEllipse(CGRect(x: 16.2 - 4.2, y: 27.8 - 2.5, width: 8.4, height: 5), color: HUDColor.hex("#F7B4BC").withAlphaComponent(0.82), in: cg)
                HUDDraw.fillEllipse(CGRect(x: 39.8 - 4.2, y: 27.8 - 2.5, width: 8.4, height: 5), color: HUDColor.hex("#F7B4BC").withAlphaComponent(0.82), in: cg)
                // Mouth
                let mouth = path { p in
                    p.move(to: CGPoint(x: 24.2, y: 27.6))
                    p.addQuadCurve(to: CGPoint(x: 28, y: 27.7), control: CGPoint(x: 26.1, y: 29.8))
                    p.addQuadCurve(to: CGPoint(x: 31.8, y: 27.6), control: CGPoint(x: 29.9, y: 29.8))
                }
                strokePath(mouth, color: eyeColor, width: 1.35, in: cg)
                // Left paw normal
                drawPaw(center: CGPoint(x: 16.5, y: 40.5), jelly: HUDColor.hex("#F6B4BC"), in: cg)
                // Right paw raised +14 at (45.2, 28, 5, 5.5)
                cg.saveGState()
                cg.translateBy(x: 45.2 + 2.5, y: 28 + 2.75)
                cg.rotate(by: 14 * .pi / 180)
                cg.translateBy(x: -(45.2 + 2.5), y: -(28 + 2.75))
                let raisedRect = CGRect(x: 45.2, y: 28, width: 5, height: 5.5)
                HUDDraw.fillEllipse(raisedRect, color: faceColor, in: cg)
                HUDDraw.stroke(ellipse(raisedRect), color: HUDColor.hex("#CFC5BC"), lineWidth: 1.05, in: cg)
                let cx: CGFloat = 47.7
                let cy: CGFloat = 30.2
                for offset in [CGPoint(x: -1.8, y: -0.6), CGPoint(x: 1.8, y: -0.6), CGPoint(x: 0, y: -1.6)] {
                    HUDDraw.fillCircle(center: CGPoint(x: cx + offset.x, y: cy + offset.y), radius: 0.75, color: HUDColor.hex("#F6B4BC"), in: cg)
                }
                HUDDraw.fillEllipse(CGRect(x: cx - 0.7, y: cy + 1.2, width: 1.4, height: 1.0), color: HUDColor.hex("#F6B4BC"), in: cg)
                cg.restoreGState()
                // Sparkle strokes
                let sparkle1 = path { p in
                    p.move(to: CGPoint(x: 51.2, y: 21.8))
                    p.addLine(to: CGPoint(x: 53.2, y: 19.6))
                }
                let sparkle2 = path { p in
                    p.move(to: CGPoint(x: 52.6, y: 25.4))
                    p.addLine(to: CGPoint(x: 55.2, y: 24.4))
                }
                strokePath(sparkle1, color: HUDColor.hex("#F6C851"), width: 1.25, in: cg)
                strokePath(sparkle2, color: HUDColor.hex("#F6C851"), width: 1.25, in: cg)
            } else {
                // Korean neutral
                HUDDraw.fillCircle(center: CGPoint(x: 20.4, y: 24.2), radius: 2.05, color: eyeColor, in: cg)
                HUDDraw.fillCircle(center: CGPoint(x: 21.0, y: 23.5), radius: 0.6, color: .white, in: cg)
                HUDDraw.fillCircle(center: CGPoint(x: 35.6, y: 24.2), radius: 2.05, color: eyeColor, in: cg)
                HUDDraw.fillCircle(center: CGPoint(x: 36.2, y: 23.5), radius: 0.6, color: .white, in: cg)
                HUDDraw.fillEllipse(CGRect(x: 16.2 - 4.2, y: 27.8 - 2.5, width: 8.4, height: 5), color: HUDColor.hex("#F7B4BC").withAlphaComponent(0.82), in: cg)
                HUDDraw.fillEllipse(CGRect(x: 39.8 - 4.2, y: 27.8 - 2.5, width: 8.4, height: 5), color: HUDColor.hex("#F7B4BC").withAlphaComponent(0.82), in: cg)
                let mouth = path { p in
                    p.move(to: CGPoint(x: 24.2, y: 27.6))
                    p.addQuadCurve(to: CGPoint(x: 28, y: 27.7), control: CGPoint(x: 26.1, y: 29.8))
                    p.addQuadCurve(to: CGPoint(x: 31.8, y: 27.6), control: CGPoint(x: 29.9, y: 29.8))
                }
                strokePath(mouth, color: eyeColor, width: 1.35, in: cg)
                drawPaw(center: CGPoint(x: 16.5, y: 40.5), jelly: HUDColor.hex("#F6B4BC"), in: cg)
                drawPaw(center: CGPoint(x: 39.5, y: 40.5), jelly: HUDColor.hex("#F6B4BC"), in: cg)
            }
        } else {
            drawFaceAndEars(rotationDegrees: 0, in: cg)
            // Eyes r2.5 with reflections r0.95 and r0.45
            for (cx, cy) in [(20.4, 24.2), (35.6, 24.2)] {
                HUDDraw.fillCircle(center: CGPoint(x: cx, y: cy), radius: 2.5, color: eyeColor, in: cg)
                HUDDraw.fillCircle(center: CGPoint(x: cx + 0.7, y: cy - 0.8), radius: 0.95, color: .white, in: cg)
                HUDDraw.fillCircle(center: CGPoint(x: cx - 0.7, y: cy + 0.7), radius: 0.45, color: .white, in: cg)
            }
            HUDDraw.fillEllipse(CGRect(x: 16.2 - 4.2, y: 27.8 - 2.5, width: 8.4, height: 5), color: HUDColor.hex("#F396A0").withAlphaComponent(0.88), in: cg)
            HUDDraw.fillEllipse(CGRect(x: 39.8 - 4.2, y: 27.8 - 2.5, width: 8.4, height: 5), color: HUDColor.hex("#F396A0").withAlphaComponent(0.88), in: cg)
            let mouth = path { p in
                p.move(to: CGPoint(x: 24.2, y: 27.6))
                p.addQuadCurve(to: CGPoint(x: 28, y: 27.7), control: CGPoint(x: 26.1, y: 29.8))
                p.addQuadCurve(to: CGPoint(x: 31.8, y: 27.6), control: CGPoint(x: 29.9, y: 29.8))
            }
            strokePath(mouth, color: eyeColor, width: 1.35, in: cg)
            drawPaw(center: CGPoint(x: 16.5, y: 39.4), jelly: HUDColor.hex("#F294A0"), in: cg)
            drawPaw(center: CGPoint(x: 39.5, y: 39.4), jelly: HUDColor.hex("#F294A0"), in: cg)

            // Crown at (19.5, 1)
            cg.saveGState()
            cg.translateBy(x: 19.5, y: 1)
            let crown = path { p in
                p.move(to: CGPoint(x: 1.2, y: 11.6))
                p.addLine(to: CGPoint(x: 0.8, y: 4.4))
                p.addLine(to: CGPoint(x: 5, y: 7.6))
                p.addLine(to: CGPoint(x: 8.5, y: 2))
                p.addLine(to: CGPoint(x: 12, y: 7.6))
                p.addLine(to: CGPoint(x: 16.2, y: 4.4))
                p.addLine(to: CGPoint(x: 15.8, y: 11.6))
                p.closeSubpath()
            }
            HUDDraw.fill(crown, color: HUDColor.hex("#F6C851"), in: cg)
            HUDDraw.stroke(crown, color: HUDColor.hex("#8C6018"), lineWidth: 1.05, in: cg)
            HUDDraw.fillCircle(center: CGPoint(x: 8.5, y: 1.8), radius: 1.15, color: HUDColor.hex("#FFE89C"), in: cg)
            HUDDraw.fill(CGRect(x: 2.2, y: 9.2, width: 12.6, height: 1.8), color: HUDColor.hex("#E8AE30"), in: cg)
            cg.restoreGState()
        }
        cg.restoreGState()
    }

    private static func drawText(for state: HUDVisualState, rightX: CGFloat, in cg: CGContext) {
        let topColor = HUDColor.hex("#FFFDF9")
        let bottomColor = state.isLocked ? HUDColor.hex("#D2B87A") : HUDColor.hex("#9A9AA0")

        switch state {
        case .korean, .other:
            let topFont = HUDFonts.rounded(size: 17, weight: .bold)
            let bottomFont = HUDFonts.system(size: 9.5, weight: .medium)
            let topAttrs = NSAttributedString(string: "한", attributes: HUDDraw.attributes(font: topFont, color: topColor, kern: -17 * 0.02))
            let bottomAttrs = NSAttributedString(string: "한글", attributes: HUDDraw.attributes(font: bottomFont, color: bottomColor))
            let topSize = HUDDraw.textSize("한", font: topFont, kern: -17 * 0.02)
            let bottomSize = HUDDraw.textSize("한글", font: bottomFont)
            let total = topSize.height + 2 + bottomSize.height
            let topY = 21 - total / 2
            HUDDraw.drawTextRightTop("한", font: topFont, color: topColor, kern: -17 * 0.02, rightX: rightX, topY: topY, in: cg)
            HUDDraw.drawTextRightTop("한글", font: bottomFont, color: bottomColor, rightX: rightX, topY: topY + topSize.height + 2, in: cg)
            _ = topAttrs
            _ = bottomAttrs
        case .english:
            let topFont = HUDFonts.rounded(size: 17, weight: .bold)
            let bottomFont = HUDFonts.mono(size: 9.5, weight: .medium)
            let topSize = HUDDraw.textSize("A", font: topFont, kern: -17 * 0.02)
            let bottomSize = HUDDraw.textSize("ENG", font: bottomFont)
            let total = topSize.height + 2 + bottomSize.height
            let topY = 21 - total / 2
            HUDDraw.drawTextRightTop("A", font: topFont, color: topColor, kern: -17 * 0.02, rightX: rightX, topY: topY, in: cg)
            HUDDraw.drawTextRightTop("ENG", font: bottomFont, color: bottomColor, rightX: rightX, topY: topY + topSize.height + 2, in: cg)
        case .capsLock, .capsUnlock:
            // Lock (and unlock mapped to language upstream)
            let symbolFont = HUDFonts.system(size: 12, weight: .heavy)
            let langFont = HUDFonts.rounded(size: 17, weight: .bold)
            let bottomFont = HUDFonts.system(size: 9.5, weight: .medium)
            let symbolSize = HUDDraw.textSize("⇪", font: symbolFont)
            let langSize = HUDDraw.textSize("A", font: langFont, kern: -17 * 0.02)
            let topHeight = max(symbolSize.height, langSize.height)
            let bottomSize = HUDDraw.textSize("대문자", font: bottomFont)
            let total = topHeight + 2 + bottomSize.height
            let topY = 21 - total / 2
            let gap: CGFloat = 3
            let groupWidth = symbolSize.width + gap + langSize.width
            let startX = rightX - groupWidth
            HUDDraw.drawText("⇪", font: symbolFont, color: HUDColor.hex("#F8CC5B"), at: CGPoint(x: startX, y: topY + (topHeight - symbolSize.height) / 2), in: cg)
            HUDDraw.drawText("A", font: langFont, color: HUDColor.hex("#F8CC5B"), kern: -17 * 0.02, at: CGPoint(x: startX + symbolSize.width + gap, y: topY + (topHeight - langSize.height) / 2), in: cg)
            HUDDraw.drawTextRightTop("대문자", font: bottomFont, color: bottomColor, rightX: rightX, topY: topY + topHeight + 2, in: cg)
        }
    }

    static func height(for animation: HUDThemeAnimation) -> CGFloat {
        let t = animation.visibleElapsedMs
        let foldStart = animation.catFoldStartMs
        if animation.reduceMotion {
            return 44
        }
        if t < foldStart {
            if let from = animation.catReopenFromHeight {
                let ratio = HUDMotion.easeOut(t / 150.0)
                return HUDMotion.lerp(from, 44, CGFloat(ratio))
            }
            let h = HUDMotion.keyframes(t, [0, 95, 150], [0, 44, 44])
            return CGFloat(h)
        } else {
            let foldT = (t - foldStart) / 140.0
            let ratio = HUDMotion.easeIn(HUDMotion.clamp(foldT))
            return 44 * CGFloat(1 - ratio)
        }
    }

    static func yOffset(for animation: HUDThemeAnimation) -> CGFloat {
        let t = animation.visibleElapsedMs
        if animation.reduceMotion {
            return 0
        }
        if t < animation.catFoldStartMs {
            if let reopenFromYOffset = animation.catReopenFromYOffset {
                let ratio = HUDMotion.easeOut(t / 150.0)
                return HUDMotion.lerp(reopenFromYOffset, 0, CGFloat(ratio))
            }
            if animation.catReopenFromHeight != nil || t >= 95 {
                return 0
            }
            return CGFloat(HUDMotion.keyframes(t, [0, 60, 95], [-44, 2, 0]))
        } else {
            let foldT = HUDMotion.easeIn(HUDMotion.clamp((t - animation.catFoldStartMs) / 140.0))
            return -44 * CGFloat(foldT)
        }
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let layout = animation.notchLayout
        let offsetX = CGFloat(layout.bodyOffsetX)
        let width = CGFloat(layout.bodyWidth)
        let capHeight = CGFloat(layout.capHeight)
        let bodyHeight = CGFloat(layout.bodyHeight)
        let h = max(0.01, height(for: animation))
        let yOffset = yOffset(for: animation)

        let totalHeight = capHeight + h
        let bottomRadius: CGFloat = (layout.hasNotch && capHeight > 0) ? 10 : 16

        cg.saveGState()
        if offsetX != 0 {
            cg.translateBy(x: offsetX, y: 0)
        }

        let bodyRect = CGRect(x: 0, y: 0, width: width, height: totalHeight)
        let bodyPath = HUDDraw.continuousBottomRoundedRect(bodyRect, bottomRadius: bottomRadius)
        HUDDraw.fill(bodyPath, color: .black, in: cg)

        let pawAllowance: CGFloat = h >= 43.5 ? CGFloat(layout.pawAllowance) : 0
        let maxContentHeight = bodyHeight + CGFloat(layout.pawAllowance)
        let contentClipHeight = min(maxContentHeight, h + pawAllowance)
        HUDDraw.withClip(rect: CGRect(x: 0, y: capHeight, width: width, height: contentClipHeight), in: cg) {
            cg.saveGState()
            cg.translateBy(x: 0, y: capHeight + yOffset)
            drawCat(for: animation.state, originX: CGFloat(layout.catOriginX), in: cg)
            drawText(for: animation.state, rightX: CGFloat(layout.textRightX), in: cg)
            cg.restoreGState()
        }
        cg.restoreGState()
    }
}
