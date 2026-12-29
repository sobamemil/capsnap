import AppKit
import CoreGraphics

@MainActor
enum MechanicalSwitcherTheme {
    static let bodySize = CGSize(width: 122, height: 42)
    static let canvasOrigin = CGPoint(x: 20, y: 16)
    static let canvasSize = CGSize(width: 162, height: 82)
    static let bottomGap: CGFloat = 24

    static let bodyRect = CGRect(origin: canvasOrigin, size: bodySize)

    static func targetPlateX(for state: HUDVisualState) -> CGFloat {
        (state == .korean) ? 8 : 58.5
    }

    static func currentPlateX(animation: HUDThemeAnimation) -> CGFloat {
        let target = targetPlateX(for: animation.state)
        guard let start = animation.mechanicalStartX else { return target }
        if animation.reduceMotion || animation.stateElapsedMs >= 160 { return target }
        let ratio = HUDMotion.keyframes(animation.stateElapsedMs, [0, 100, 135, 160], [0, 1.03, 0.99, 1.0]) / 1.0
        let distance = target - start
        return start + distance * CGFloat(min(max(ratio, 0), 1.04))
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let ox = canvasOrigin.x
        let oy = canvasOrigin.y

        // Body with single shadow
        let body = CGRect(origin: canvasOrigin, size: bodySize)
        let bodyPath = HUDDraw.roundedRect(body, radius: 12)
        HUDDraw.withShadow(in: cg, offset: CGSize(width: 0, height: 4), blur: 12, color: NSColor.black.withAlphaComponent(0.16)) {
            HUDDraw.fill(bodyPath, color: HUDColor.hex("#1A1A1D"), in: cg)
        }
        let borderColor = animation.isDark
            ? NSColor.white.withAlphaComponent(0.13)
            : NSColor.black.withAlphaComponent(0.22)
        let insetBody = body.insetBy(dx: 0.5, dy: 0.5)
        HUDDraw.stroke(HUDDraw.roundedRect(insetBody, radius: 11.5), color: borderColor, lineWidth: 1, in: cg)

        // Track
        let trackRect = CGRect(x: ox + 5, y: oy + 5, width: 105, height: 32)
        let trackPath = HUDDraw.roundedRect(trackRect, radius: 8)
        HUDDraw.fill(trackPath, color: HUDColor.hex("#111113"), in: cg)
        HUDDraw.stroke(HUDDraw.roundedRect(trackRect.insetBy(dx: 0.5, dy: 0.5), radius: 7.5), color: NSColor.black.withAlphaComponent(0.65), lineWidth: 1, in: cg)

        // Labels: unselected base
        let font = HUDFonts.system(size: 16, weight: .semibold)
        let unselected = HUDColor.hex("#68686E")
        HUDDraw.drawTextCenter("한", font: font, color: unselected, center: CGPoint(x: ox + 33.25, y: oy + 21), in: cg)
        HUDDraw.drawTextCenter("A", font: font, color: unselected, center: CGPoint(x: ox + 83.75, y: oy + 21), in: cg)

        // Selection plate
        let plateX = ox + currentPlateX(animation: animation)
        let plateRect = CGRect(x: plateX, y: oy + 8, width: 50.5, height: 26)
        let platePath = HUDDraw.roundedRect(plateRect, radius: 6)
        HUDDraw.withShadow(in: cg, offset: CGSize(width: 0, height: 1), blur: 2, color: NSColor.black.withAlphaComponent(0.35)) {
            HUDDraw.fill(platePath, color: HUDColor.hex("#F4F4F0"), in: cg)
        }
        HUDDraw.stroke(HUDDraw.roundedRect(plateRect.insetBy(dx: 0.5, dy: 0.5), radius: 5.5), color: NSColor.black.withAlphaComponent(0.06), lineWidth: 1, in: cg)

        // Dark labels masked to plate
        let selectedColor = HUDColor.hex("#141416")
        HUDDraw.withClip(platePath, in: cg) {
            HUDDraw.drawTextCenter("한", font: font, color: selectedColor, center: CGPoint(x: ox + 33.25, y: oy + 21), in: cg)
            HUDDraw.drawTextCenter("A", font: font, color: selectedColor, center: CGPoint(x: ox + 83.75, y: oy + 21), in: cg)
        }

        // Pin hole
        let pinCenter = CGPoint(x: ox + 116, y: oy + 21)
        var pinColor = HUDColor.hex("#2C2C30")
        if animation.state.isLocked {
            pinColor = HUDColor.hex("#FF5C00")
        } else if (animation.state == .capsUnlock || animation.isCapsUnlockTransition)
            && !animation.reduceMotion
            && animation.stateElapsedMs < 90 {
            let t = animation.stateElapsedMs / 90.0
            pinColor = HUDColor.hex("#FF5C00").blended(withFraction: CGFloat(t), of: HUDColor.hex("#2C2C30")) ?? pinColor
        }
        HUDDraw.fillCircle(center: pinCenter, radius: 2, color: pinColor, in: cg)

        // Caps lock glyph at A plate top-right
        if animation.state.isLocked {
            let glyphFont = HUDFonts.system(size: 8, weight: .bold)
            let color = HUDColor.hex("#C2410C")
            HUDDraw.drawTextRightTop("⇪", font: glyphFont, color: color, rightX: ox + 105, topY: oy + 10, in: cg)
        }
    }
}
