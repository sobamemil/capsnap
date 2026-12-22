import AppKit
import CoreGraphics

@MainActor
enum SplitFlapTheme {
    static let bodySize = CGSize(width: 64, height: 74)
    static let canvasOrigin = CGPoint(x: 19, y: 18)
    static let canvasSize = CGSize(width: 102, height: 18 + 74 + 24)
    static let bottomGap: CGFloat = 24
    static let bodyRect = CGRect(origin: canvasOrigin, size: bodySize)

    private static let letterFont = HUDFonts.system(size: 38, weight: .semibold)
    private static let letterKern: CGFloat = -38 * 0.03

    private static func drawLetterTop(_ text: String, color: NSColor, ox: CGFloat, oy: CGFloat, in cg: CGContext, alpha: CGFloat = 1) {
        HUDDraw.withClip(rect: CGRect(x: ox, y: oy, width: 64, height: 37), in: cg) {
            let c = color.withAlphaComponent(color.alphaComponent * alpha)
            HUDDraw.drawTextBaselineCenter(
                text,
                font: letterFont,
                color: c,
                kern: letterKern,
                centerX: ox + 32,
                baselineY: oy + 37 + letterFont.capHeight / 2,
                in: cg
            )
        }
    }

    private static func drawLetterBottom(_ text: String, color: NSColor, ox: CGFloat, oy: CGFloat, in cg: CGContext, alpha: CGFloat = 1) {
        HUDDraw.withClip(rect: CGRect(x: ox, y: oy + 37, width: 64, height: 37), in: cg) {
            let c = color.withAlphaComponent(color.alphaComponent * alpha)
            HUDDraw.drawTextBaselineCenter(
                text,
                font: letterFont,
                color: c,
                kern: letterKern,
                centerX: ox + 32,
                baselineY: oy + 37 + letterFont.capHeight / 2,
                in: cg
            )
        }
    }

    /// Draws a clipped top/bottom flap rotated around the hinge at local y=37.
    private static func drawRotatedFlap(
        text: String,
        isTop: Bool,
        angleDegrees: CGFloat,
        isBackFacing: Bool,
        background: NSColor,
        letterColor: NSColor,
        ox: CGFloat,
        oy: CGFloat,
        in cg: CGContext
    ) {
        let hinge = CGPoint(x: ox, y: oy + 37)
        let rad = angleDegrees * .pi / 180
        let cosA = cos(rad)
        let sinA = sin(rad)
        let perspective: CGFloat = 240
        // Projected height scaling with mild perspective
        let projectedScale = max(0.02, abs(cosA) * perspective / (perspective + max(0, sinA) * 40))

        cg.saveGState()
        // Clip to the flap region we're drawing into
        let clipRect = isTop
            ? CGRect(x: ox, y: oy, width: 64, height: 37)
            : CGRect(x: ox, y: oy + 37, width: 64, height: 37)
        cg.clip(to: clipRect)

        cg.translateBy(x: hinge.x, y: hinge.y)
        cg.scaleBy(x: 1, y: projectedScale)
        cg.translateBy(x: -hinge.x, y: -hinge.y)

        let plateRect = isTop
            ? CGRect(x: ox, y: oy, width: 64, height: 37)
            : CGRect(x: ox, y: oy + 37, width: 64, height: 37)
        HUDDraw.fill(HUDDraw.roundedRect(plateRect, radius: 0), color: background, in: cg)

        if !isBackFacing {
            if isTop {
                HUDDraw.withClip(rect: CGRect(x: ox, y: oy, width: 64, height: 37), in: cg) {
                    HUDDraw.drawTextBaselineCenter(
                        text,
                        font: letterFont,
                        color: letterColor,
                        kern: letterKern,
                        centerX: ox + 32,
                        baselineY: oy + 37 + letterFont.capHeight / 2,
                        in: cg
                    )
                }
            } else {
                HUDDraw.withClip(rect: CGRect(x: ox, y: oy + 37, width: 64, height: 37), in: cg) {
                    HUDDraw.drawTextBaselineCenter(
                        text,
                        font: letterFont,
                        color: letterColor,
                        kern: letterKern,
                        centerX: ox + 32,
                        baselineY: oy + 37 + letterFont.capHeight / 2,
                        in: cg
                    )
                }
            }
        } else {
            // Back face: subtle shading gradient approximation
            HUDDraw.fill(CGRect(x: ox, y: oy, width: 64, height: 74), color: HUDColor.hex("#323237"), in: cg)
        }
        cg.restoreGState()
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let ox = canvasOrigin.x
        let oy = canvasOrigin.y
        let body = CGRect(origin: canvasOrigin, size: bodySize)
        let bodyPath = HUDDraw.roundedRect(body, radius: 9)
        HUDDraw.withShadow(in: cg, offset: CGSize(width: 0, height: 6), blur: 14, color: NSColor.black.withAlphaComponent(0.16)) {
            HUDDraw.fill(bodyPath, color: HUDColor.hex("#111113"), in: cg)
        }
        let borderColor = animation.isDark
            ? NSColor.white.withAlphaComponent(0.12)
            : NSColor.black.withAlphaComponent(0.35)

        HUDDraw.withClip(bodyPath, in: cg) {
        let topPlate = CGRect(x: ox, y: oy, width: 64, height: 37)
        let bottomPlate = CGRect(x: ox, y: oy + 37, width: 64, height: 37)
        let topPath = HUDDraw.roundedRect(topPlate, radius: 9, corners: [.layerMinXMinYCorner, .layerMaxXMinYCorner])
        let bottomPath = HUDDraw.roundedRect(bottomPlate, radius: 9, corners: [.layerMinXMaxYCorner, .layerMaxXMaxYCorner])
        HUDDraw.withClip(topPath, in: cg) {
            HUDDraw.fill(topPlate, color: HUDColor.hex("#242428"), in: cg)
        }
        HUDDraw.withClip(bottomPath, in: cg) {
            HUDDraw.fill(bottomPlate, color: HUDColor.hex("#19191C"), in: cg)
        }

        let currentText = animation.state.isLocked ? "A" : (animation.state == .korean ? "한" : "A")
        let skipFlip = animation.reduceMotion
            || animation.previousState == nil
            || animation.splitFlapRapidReentry
            || animation.stateElapsedMs >= 140
        let previousText: String? = {
            guard !skipFlip, let prev = animation.previousState else { return nil }
            return prev.isLocked ? "A" : (prev == .korean ? "한" : "A")
        }()

        let letterColor = HUDColor.hex("#F4F4F0")
        let elapsed = animation.stateElapsedMs

        if skipFlip || previousText == nil {
            // Final static letter
            drawLetterTop(currentText, color: letterColor, ox: ox, oy: oy, in: cg)
            drawLetterBottom(currentText, color: letterColor, ox: ox, oy: oy, in: cg)
        } else if elapsed < 70 {
            // New top plate fixed, old bottom fixed. Old top folds 0 -> 90 forward.
            drawLetterTop(currentText, color: letterColor, ox: ox, oy: oy, in: cg)
            if let prev = previousText {
                drawLetterBottom(prev, color: letterColor, ox: ox, oy: oy, in: cg)
                let t = elapsed / 70.0
                let angle = CGFloat(HUDMotion.easeOut(t)) * 90
                let back = angle >= 89.5
                drawRotatedFlap(
                    text: prev,
                    isTop: true,
                    angleDegrees: angle,
                    isBackFacing: back,
                    background: back ? HUDColor.hex("#323237") : HUDColor.hex("#242428"),
                    letterColor: letterColor,
                    ox: ox,
                    oy: oy,
                    in: cg
                )
            }
        } else {
            // New top fixed, old bottom fixed. New bottom unfolds -90 -> 0.
            drawLetterTop(currentText, color: letterColor, ox: ox, oy: oy, in: cg)
            if let prev = previousText {
                drawLetterBottom(prev, color: letterColor, ox: ox, oy: oy, in: cg)
            }
            let t = (elapsed - 70) / 70.0
            let angle = -(1 - CGFloat(HUDMotion.easeOut(t))) * 90
            let showingBack = t < 0.02
            drawRotatedFlap(
                text: currentText,
                isTop: false,
                angleDegrees: angle,
                isBackFacing: showingBack,
                background: showingBack ? HUDColor.hex("#323237") : HUDColor.hex("#19191C"),
                letterColor: letterColor,
                ox: ox,
                oy: oy,
                in: cg
            )
        }

        // Seam and hinges fixed
        HUDDraw.fill(CGRect(x: ox, y: oy + 37 - 0.75, width: 64, height: 1.5), color: HUDColor.hex("#0B0B0D"), in: cg)
        HUDDraw.fill(HUDDraw.roundedRect(CGRect(x: ox + 2, y: oy + 33, width: 3, height: 8), radius: 1), color: HUDColor.hex("#525258"), in: cg)
        HUDDraw.fill(HUDDraw.roundedRect(CGRect(x: ox + 59, y: oy + 33, width: 3, height: 8), radius: 1), color: HUDColor.hex("#525258"), in: cg)

        // Lock tab
        if animation.state.isLocked {
            let tabRect = CGRect(x: ox + 46, y: oy + 1, width: 17, height: 17)
            let tabPath = HUDDraw.roundedRect(tabRect, radius: 17, corners: [.layerMinXMaxYCorner])
            // Custom shape: square top-right corner, bottom-left rounded r6
            let path = CGMutablePath()
            let r: CGFloat = 6
            let minX = tabRect.minX, maxX = tabRect.maxX, minY = tabRect.minY, maxY = tabRect.maxY
            path.move(to: CGPoint(x: minX, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: maxY))
            path.addLine(to: CGPoint(x: minX + r, y: maxY))
            path.addArc(center: CGPoint(x: minX + r, y: maxY - r), radius: r, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
            path.addLine(to: CGPoint(x: minX, y: minY))
            path.closeSubpath()
            _ = tabPath
            HUDDraw.fill(path, color: HUDColor.hex("#FF5C00"), in: cg)
            let font = HUDFonts.system(size: 10, weight: .heavy)
            HUDDraw.drawTextCenter("⇪", font: font, color: .white, center: CGPoint(x: tabRect.midX, y: tabRect.midY), in: cg)
        }
        }

        // Inset inner border on top of all plates, hinges, letters and lock tab.
        HUDDraw.stroke(HUDDraw.roundedRect(body.insetBy(dx: 0.5, dy: 0.5), radius: 8.5), color: borderColor, lineWidth: 1, in: cg)
    }
}
