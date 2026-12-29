import AppKit
import CoreGraphics

@MainActor
enum PixelShibaTheme {
    static let floorY: CGFloat = 60
    static let shibaOriginY: CGFloat = 20
    static let bubbleOriginY: CGFloat = 22
    static let bubbleGap: CGFloat = 6
    static let canvasHeight: CGFloat = 80
    static let bottomGap: CGFloat = 20

    static func totalWidth(for state: HUDVisualState) -> CGFloat {
        state.isLocked ? 126 : 92
    }

    static func canvasSize(for state: HUDVisualState) -> CGSize {
        CGSize(width: totalWidth(for: state) + 20, height: canvasHeight)
    }

    static func contentOriginX(for state: HUDVisualState) -> CGFloat {
        (canvasSize(for: state).width - totalWidth(for: state)) / 2
    }

    private static let palette: [Character: NSColor] = [
        "O": HUDColor.hex("#4A2E1E"),
        "T": HUDColor.hex("#D99452"),
        "S": HUDColor.hex("#C27B3B"),
        "C": HUDColor.hex("#FFF6E5"),
        "E": HUDColor.hex("#261B16"),
        "P": HUDColor.hex("#F4A0A8"),
        "B": HUDColor.hex("#F28D97"),
        "D": HUDColor.hex("#D15B47"),
        "G": HUDColor.hex("#F6C851"),
    ]

    private static let koreanRows = [
        "................",
        ".....O.......O..",
        "....OTO.....OTO.",
        "....OTCOOOOOCTO.",
        "....OTTTTTTTTTO.",
        "...OTTCCTTTCCTTO",
        "...OCTTETTTETTCO",
        "...OCCCCCOCCCCCO",
        ".OO.OPCCCCCCCPO.",
        "OCTO.OOOOOOOOO..",
        "OTSO.ODDDGDDDO..",
        ".OTTOOTCCCCCTO..",
        "..OTTTTCCCCCTTO.",
        "...OOTTTCCCTTTO.",
        ".....OCCOOOCCO..",
        "................",
    ]

    private static let englishRows = [
        "................",
        ".....O.......O..",
        "....OTO.....OTO.",
        "....OTCOOOOOCTO.",
        "....OTCCTTTCCTO.",
        "...OTTTETTTETTTO",
        ".OOOCTETETETETCO",
        "OCTOCCCCCOCCCCCO",
        "OTSOOPCCCPCCCPO.",
        ".OTT.OOOOOOOOO..",
        "..OTTODDDGDDDO..",
        "...OTOTCCCCCTO..",
        "....OTTCCCCCTTO.",
        "....OTTTCCCTTTO.",
        ".....OCCOOOCCO..",
        "................",
    ]

    private static let lockRows = [
        ".....O.......O..",
        "....OTO.....OTO.",
        "....OTCOOOOOCTO.",
        "....OTTTTTTTTTO.",
        "...OTTCCTTTCCTTO",
        "...OCTTETTTETTCO",
        "...OCCCCCOCCCCCO",
        ".OO.OBCCCCCCCBO.",
        "OCTO.OOOOOOOOO..",
        "OTSO.ODDDGDDDO..",
        ".OTTOOTCCCCCTO..",
        "..OTTTTCCCCCTTO.",
        "...OTTTTCCCTTTO.",
        "....OOTOCCCOTO..",
        ".....OCOOOOOCO..",
        ".....OOO...OOO..",
    ]

    private static func rows(for state: HUDVisualState) -> [String] {
        if state.isLocked { return lockRows }
        if state == .korean { return koreanRows }
        return englishRows
    }

    private static func fillPixel(_ rect: CGRect, color: NSColor, in cg: CGContext) {
        cg.saveGState()
        cg.setShouldAntialias(false)
        cg.setFillColor(color.cgColor)
        cg.fill(rect)
        cg.restoreGState()
    }

    private static func jumpOffset(for animation: HUDThemeAnimation) -> CGFloat {
        if animation.reduceMotion { return 0 }
        let t = max(0, animation.visibleElapsedMs - animation.shibaJumpStartMs)
        guard t > 0, t < 120 else { return 0 }
        let value = HUDMotion.keyframes(t, [0, 55, 120], [0, -8, 0])
        return CGFloat(value)
    }

    private static func drawShiba(
        ox: CGFloat,
        oy: CGFloat,
        state: HUDVisualState,
        jumpY: CGFloat,
        backingScale: CGFloat,
        in cg: CGContext
    ) {
        let cell: CGFloat = 2.5
        let snapTo1x = backingScale <= 1.01
        let rows = rows(for: state)
        for (rowIndex, row) in rows.enumerated() {
            let rawY0 = oy + jumpY + CGFloat(rowIndex) * cell
            let rawY1 = oy + jumpY + CGFloat(rowIndex + 1) * cell
            let y0 = snapTo1x ? rawY0.rounded() : rawY0
            let y1 = snapTo1x ? rawY1.rounded() : rawY1
            let chars = Array(row)
            for (colIndex, char) in chars.enumerated() {
                guard let color = palette[char] else { continue }
                let rawX0 = ox + CGFloat(colIndex) * cell
                let rawX1 = ox + CGFloat(colIndex + 1) * cell
                let x0 = snapTo1x ? rawX0.rounded() : rawX0
                let x1 = snapTo1x ? rawX1.rounded() : rawX1
                let rect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                fillPixel(rect, color: color, in: cg)
            }
        }
    }

    private static func drawStar(x0: CGFloat, y0: CGFloat, in cg: CGContext) {
        let cell: CGFloat = 3
        let arms = HUDColor.hex("#F5B841")
        let center = HUDColor.hex("#FFF2C6")
        let positions: [(Int, Int, NSColor)] = [
            (1, 0, arms), (0, 1, arms), (1, 1, center), (2, 1, arms), (1, 2, arms),
        ]
        for (cx, cy, color) in positions {
            fillPixel(CGRect(x: x0 + CGFloat(cx) * cell, y: y0 + CGFloat(cy) * cell, width: cell, height: cell), color: color, in: cg)
        }
    }

    private static func drawBubble(ox: CGFloat, oy: CGFloat, state: HUDVisualState, in cg: CGContext) {
        let locked = state.isLocked
        let cols = locked ? 40 : 23
        let cell: CGFloat = 2
        let outline = HUDColor.hex("#231F20")
        let interior = locked ? HUDColor.hex("#FFF2C6") : HUDColor.hex("#FFFDF7")
        let leftEdge = 3

        for y in 0..<15 {
            var start = leftEdge
            var end = cols - 1
            if y == 0 { start += 2; end -= 2 }
            else if y == 1 { start += 1; end -= 1 }
            for x in start...end {
                let isBorder = (y == 0 || y == 14 || x == start || x == end)
                // Left opening at y=7,8,9
                if x == leftEdge && (y == 7 || y == 8 || y == 9) && start == leftEdge {
                    continue
                }
                let color = isBorder ? outline : interior
                fillPixel(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell), color: color, in: cg)
            }
        }

        // Tail outline path cells (2,6)->(1,7)->(0,8)->(1,9)->(2,10)
        let tailPoints: [(Int, Int, NSColor)] = [
            (2, 6, outline), (1, 7, outline), (0, 8, outline), (1, 9, outline), (2, 10, outline),
        ]
        for (x, y, color) in tailPoints {
            fillPixel(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell), color: color, in: cg)
        }
        // Tail interior fill
        for (x, y) in [(1, 8), (2, 7), (2, 8), (2, 9), (3, 7), (3, 8), (3, 9)] {
            fillPixel(CGRect(x: ox + CGFloat(x) * cell, y: oy + CGFloat(y) * cell, width: cell, height: cell), color: interior, in: cg)
        }
        // Re-draw opening border edges around tail mouth
        fillPixel(CGRect(x: ox + 3 * cell, y: oy + 6 * cell, width: cell, height: cell), color: outline, in: cg)
        fillPixel(CGRect(x: ox + 3 * cell, y: oy + 10 * cell, width: cell, height: cell), color: outline, in: cg)

        // Text centered in body
        let bodyCenterX = ox + CGFloat(leftEdge + cols - 1) * cell / 2
        let bodyCenterY = oy + 7.5 * cell
        switch state {
        case .korean:
            let font = HUDFonts.system(size: 15, weight: .heavy)
            HUDDraw.drawTextCenter("한", font: font, color: outline, center: CGPoint(x: bodyCenterX, y: bodyCenterY), in: cg)
        case .english, .other:
            let font = HUDFonts.mono(size: 16, weight: .heavy)
            HUDDraw.drawTextCenter("A", font: font, color: outline, center: CGPoint(x: bodyCenterX, y: bodyCenterY), in: cg)
        case .capsLock, .capsUnlock:
            let font = HUDFonts.mono(size: 12, weight: .black)
            HUDDraw.drawTextCenter("⇪ CAPS", font: font, color: HUDColor.hex("#B84414"), kern: -12 * 0.03, center: CGPoint(x: bodyCenterX, y: bodyCenterY), in: cg)
        }
    }

    static func draw(cg: CGContext, size: CGSize, animation: HUDThemeAnimation) {
        let state = animation.state.isLocked ? HUDVisualState.capsLock : animation.state
        let ox = contentOriginX(for: state)
        let jumpY = jumpOffset(for: animation)
        let locked = state.isLocked

        // Airborne pixel shadow
        if jumpY < 0 {
            let shadowRect = CGRect(x: ox + 20 - 13, y: floorY - 3, width: 26, height: 3)
            fillPixel(shadowRect, color: NSColor.black.withAlphaComponent(0.45), in: cg)
        }

        // Shiba
        drawShiba(ox: ox, oy: shibaOriginY, state: state, jumpY: jumpY, backingScale: animation.backingScale, in: cg)

        // Lock star above head; head center x=24
        if locked {
            let starX = ox + 24 - 4.5
            let starY = shibaOriginY - 2 - 9 + jumpY
            drawStar(x0: starX, y0: starY, in: cg)
        }

        // Bubble
        let bubbleW: CGFloat = locked ? 80 : 46
        let bubbleX = ox + 40 + bubbleGap
        // Slight shift so total width fits when bubble is wider than 40+gap+80? 40+6+80=126 exactly
        _ = bubbleW
        drawBubble(ox: bubbleX, oy: bubbleOriginY, state: state, in: cg)
    }
}
