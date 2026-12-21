#!/usr/bin/env swift
//
//  generate_icon.swift
//  CapSnap
//
//  Pure CoreGraphics + AppKit renderer for the CapSnap macOS app icon.
//  Produces Assets/AppIcon.icns (via iconutil) and Assets/AppIcon-512.png.
//
//  Usage: swift Scripts/generate_icon.swift
//

import Foundation
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// MARK: - Color / Gradient helpers

private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

private func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    return CGColor(colorSpace: sRGB, components: [r, g, b, a])!
}

private func hex(_ value: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((value >> 16) & 0xFF) / 255.0
    let g = CGFloat((value >> 8) & 0xFF) / 255.0
    let b = CGFloat(value & 0xFF) / 255.0
    return rgba(r, g, b, alpha)
}

private func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    let colors = stops.map { $0.1 } as CFArray
    let locations = stops.map { $0.0 }
    return CGGradient(colorsSpace: sRGB, colors: colors, locations: locations)!
}

private func drawLinear(
    _ ctx: CGContext,
    _ g: CGGradient,
    from start: CGPoint,
    to end: CGPoint,
    options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
) {
    ctx.drawLinearGradient(g, start: start, end: end, options: options)
}

private func drawRadial(
    _ ctx: CGContext,
    _ g: CGGradient,
    center: CGPoint,
    radius: CGFloat,
    options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
) {
    ctx.drawRadialGradient(
        g,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: radius,
        options: options
    )
}

// MARK: - Path helpers

/// Continuous-curvature "squircle" (superellipse) matching the macOS icon silhouette.
private func squirclePath(in rect: CGRect, n: CGFloat = 5.0, samples: Int = 720) -> CGPath {
    let path = CGMutablePath()
    let cx = rect.midX
    let cy = rect.midY
    let a = rect.width / 2.0
    let b = rect.height / 2.0
    let exponent = 2.0 / n

    for i in 0...samples {
        let t = CGFloat(i) / CGFloat(samples) * 2.0 * .pi
        let c = cos(t)
        let s = sin(t)
        let x = cx + a * copysign(pow(abs(c), exponent), c)
        let y = cy + b * copysign(pow(abs(s), exponent), s)
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

private func roundedRectPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private func insetRect(_ rect: CGRect, by d: CGFloat) -> CGRect {
    return rect.insetBy(dx: d, dy: d)
}

// MARK: - Typography helpers

/// Builds a y-up glyph outline path with the baseline at y = 0.
private func glyphPath(for text: String, font: CTFont) -> CGPath {
    let attributes: [CFString: Any] = [kCTFontAttributeName: font]
    let attributed = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attributes as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attributed)
    let combined = CGMutablePath()

    let runs = CTLineGetGlyphRuns(line) as! [CTRun]
    for run in runs {
        let count = CTRunGetGlyphCount(run)
        guard count > 0 else { continue }
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        let range = CFRange(location: 0, length: count)
        CTRunGetGlyphs(run, range, &glyphs)
        CTRunGetPositions(run, range, &positions)

        let runAttributes = CTRunGetAttributes(run) as NSDictionary
        guard runAttributes[kCTFontAttributeName as String] != nil else { continue }
        let runFont = runAttributes[kCTFontAttributeName as String] as! CTFont

        for i in 0..<count {
            guard let outline = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
            var transform = CGAffineTransform(translationX: positions[i].x, y: positions[i].y)
            if let moved = outline.copy(using: &transform) {
                combined.addPath(moved)
            }
        }
    }
    return combined
}

private func font(named name: String, size: CGFloat, fallbackWeight: NSFont.Weight) -> CTFont {
    if let nsFont = NSFont(name: name, size: size) {
        return nsFont as CTFont
    }
    return NSFont.systemFont(ofSize: size, weight: fallbackWeight) as CTFont
}

private func systemFont(size: CGFloat, weight: NSFont.Weight) -> CTFont {
    return NSFont.systemFont(ofSize: size, weight: weight) as CTFont
}

// MARK: - Icon renderer (design space 1024 x 1024, origin top-left, y down)

private func drawIcon(in ctx: CGContext, pixelSize: CGFloat) {
    let tiny = pixelSize <= 16.5
    let small = pixelSize <= 32.5
    let compact = pixelSize <= 64.5

    ctx.saveGState()
    ctx.translateBy(x: 0, y: pixelSize)
    ctx.scaleBy(x: pixelSize / 1024.0, y: -pixelSize / 1024.0)
    defer { ctx.restoreGState() }

    // ---------------------------------------------------------------- Backdrop
    let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = squirclePath(in: bodyRect, n: 5.0)

    // Soft ambient shadow beneath the icon tile.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: tiny ? 10 : 18),
        blur: tiny ? 14 : 40,
        color: rgba(0.0, 0.01, 0.04, tiny ? 0.40 : 0.46)
    )
    ctx.addPath(bodyPath)
    ctx.setFillColor(hex(0x0C1120))
    ctx.fillPath()
    ctx.restoreGState()

    // Tile fill: deep indigo slate gradient with cool glows.
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()

    drawLinear(
        ctx,
        gradient([
            (0.00, hex(0x313B6B)),
            (0.42, hex(0x1C2448)),
            (0.78, hex(0x10152B)),
            (1.00, hex(0x090C18))
        ]),
        from: CGPoint(x: 512, y: 100),
        to: CGPoint(x: 512, y: 924)
    )

    if !tiny {
        drawRadial(
            ctx,
            gradient([
                (0.00, rgba(0.32, 0.46, 1.00, small ? 0.34 : 0.44)),
                (0.55, rgba(0.28, 0.36, 0.90, 0.14)),
                (1.00, rgba(0.28, 0.36, 0.90, 0.00))
            ]),
            center: CGPoint(x: 318, y: 250),
            radius: 560
        )
        drawRadial(
            ctx,
            gradient([
                (0.00, rgba(0.42, 0.26, 0.86, small ? 0.22 : 0.32)),
                (0.60, rgba(0.30, 0.20, 0.70, 0.08)),
                (1.00, rgba(0.30, 0.20, 0.70, 0.00))
            ]),
            center: CGPoint(x: 800, y: 848),
            radius: 520
        )
        // Soft top sheen.
        drawLinear(
            ctx,
            gradient([
                (0.00, rgba(1.0, 1.0, 1.0, 0.10)),
                (0.40, rgba(1.0, 1.0, 1.0, 0.00))
            ]),
            from: CGPoint(x: 512, y: 100),
            to: CGPoint(x: 512, y: 420)
        )
    }

    // Bottom vignette for depth.
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(0.0, 0.0, 0.0, 0.00)),
            (1.00, rgba(0.0, 0.0, 0.0, 0.38))
        ]),
        from: CGPoint(x: 512, y: 640),
        to: CGPoint(x: 512, y: 924)
    )

    // Luminous inner rim light (strong at top, fading toward bottom).
    let rimPath = squirclePath(in: insetRect(bodyRect, by: 4), n: 5.0)
    ctx.saveGState()
    ctx.setLineWidth(8)
    ctx.addPath(rimPath)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(0.82, 0.90, 1.00, 0.52)),
            (0.35, rgba(0.72, 0.82, 1.00, 0.16)),
            (0.70, rgba(0.72, 0.82, 1.00, 0.04)),
            (1.00, rgba(0.72, 0.82, 1.00, 0.10))
        ]),
        from: CGPoint(x: 512, y: 104),
        to: CGPoint(x: 512, y: 920)
    )
    ctx.restoreGState()
    ctx.restoreGState()

    // Crisp outer hairline.
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.setLineWidth(2.5)
    ctx.setStrokeColor(rgba(0.02, 0.03, 0.08, 0.55))
    ctx.strokePath()
    ctx.restoreGState()

    // ---------------------------------------------------------------- Keycap
    let faceRect = CGRect(x: 262, y: 318, width: 500, height: 356)
    let faceRadius: CGFloat = 62
    let baseRect = CGRect(x: 244, y: 340, width: 536, height: 392)
    let baseRadius: CGFloat = 84

    let facePath = roundedRectPath(faceRect, radius: faceRadius)
    let basePath = roundedRectPath(baseRect, radius: baseRadius)

    // Ambient glow behind the keycap.
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    if !tiny {
        drawLinear(
            ctx,
            gradient([
                (0.00, rgba(0.36, 0.50, 1.00, 0.00)),
                (0.50, rgba(0.36, 0.50, 1.00, small ? 0.14 : 0.20)),
                (1.00, rgba(0.36, 0.50, 1.00, 0.00))
            ]),
            from: CGPoint(x: 512, y: 250),
            to: CGPoint(x: 512, y: 800)
        )
    }

    // Keycap drop shadow.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: tiny ? 22 : 34),
        blur: tiny ? 20 : 46,
        color: rgba(0.0, 0.01, 0.05, 0.58)
    )
    ctx.addPath(basePath)
    ctx.setFillColor(hex(0x3A4258))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.restoreGState()

    // Keycap skirt (base body).
    ctx.saveGState()
    ctx.addPath(basePath)
    ctx.clip()
    drawLinear(
        ctx,
        gradient([
            (0.00, hex(0xB9C0D2)),
            (0.30, hex(0x8A93AA)),
            (0.68, hex(0x646D86)),
            (1.00, hex(0x434C64))
        ]),
        from: CGPoint(x: 512, y: 340),
        to: CGPoint(x: 512, y: 732)
    )
    // Side falloff to round the skirt.
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(0.05, 0.07, 0.14, 0.34)),
            (0.10, rgba(0.05, 0.07, 0.14, 0.00)),
            (0.90, rgba(0.05, 0.07, 0.14, 0.00)),
            (1.00, rgba(0.05, 0.07, 0.14, 0.34))
        ]),
        from: CGPoint(x: 244, y: 536),
        to: CGPoint(x: 780, y: 536)
    )
    // Bottom bounce light on the skirt lip.
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(1.0, 1.0, 1.0, 0.00)),
            (0.82, rgba(1.0, 1.0, 1.0, 0.05)),
            (1.00, rgba(1.0, 1.0, 1.0, 0.20))
        ]),
        from: CGPoint(x: 512, y: 620),
        to: CGPoint(x: 512, y: 732)
    )
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(roundedRectPath(insetRect(baseRect, by: 1.5), radius: baseRadius - 1.5))
    ctx.setLineWidth(3)
    ctx.setStrokeColor(rgba(0.95, 0.97, 1.0, 0.22))
    ctx.strokePath()
    ctx.restoreGState()

    // Contact shadow cast by the face onto the skirt.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: 16),
        blur: 24,
        color: rgba(0.04, 0.06, 0.12, 0.46)
    )
    ctx.addPath(facePath)
    ctx.setFillColor(hex(0xDDE2EC))
    ctx.fillPath()
    ctx.restoreGState()

    // Keycap face (light silver-anodized top surface).
    ctx.saveGState()
    ctx.addPath(facePath)
    ctx.clip()
    drawLinear(
        ctx,
        gradient([
            (0.00, hex(0xFFFFFF)),
            (0.38, hex(0xF7F9FC)),
            (0.72, hex(0xE6EAF3)),
            (1.00, hex(0xCFD6E5))
        ]),
        from: CGPoint(x: 512, y: 318),
        to: CGPoint(x: 512, y: 674)
    )
    // Directional sheen from the upper-left.
    if !tiny {
        drawRadial(
            ctx,
            gradient([
                (0.00, rgba(1.0, 1.0, 1.0, 0.55)),
                (0.60, rgba(1.0, 1.0, 1.0, 0.10)),
                (1.00, rgba(1.0, 1.0, 1.0, 0.00))
            ]),
            center: CGPoint(x: 372, y: 392),
            radius: 340
        )
    }
    // Concave top-left inner shading.
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(0.14, 0.19, 0.32, 0.22)),
            (0.55, rgba(0.14, 0.19, 0.32, 0.05)),
            (1.00, rgba(0.14, 0.19, 0.32, 0.00))
        ]),
        from: CGPoint(x: 512, y: 318),
        to: CGPoint(x: 512, y: 404)
    )
    // Soft bottom bounce inside the face.
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(1.0, 1.0, 1.0, 0.00)),
            (1.00, rgba(1.0, 1.0, 1.0, 0.55))
        ]),
        from: CGPoint(x: 512, y: 610),
        to: CGPoint(x: 512, y: 674)
    )
    // Side wrapping shade.
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(0.20, 0.25, 0.40, 0.13)),
            (0.08, rgba(0.20, 0.25, 0.40, 0.00)),
            (0.92, rgba(0.20, 0.25, 0.40, 0.00)),
            (1.00, rgba(0.20, 0.25, 0.40, 0.13))
        ]),
        from: CGPoint(x: 262, y: 496),
        to: CGPoint(x: 762, y: 496)
    )
    ctx.restoreGState()

    // Face rim: bright top edge tapering to a cool gray bottom edge.
    ctx.saveGState()
    ctx.addPath(roundedRectPath(insetRect(faceRect, by: 2), radius: faceRadius - 2))
    ctx.setLineWidth(4)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(1.0, 1.0, 1.0, 0.98)),
            (0.45, rgba(1.0, 1.0, 1.0, 0.72)),
            (0.80, rgba(0.72, 0.77, 0.88, 0.95)),
            (1.00, rgba(0.55, 0.61, 0.74, 0.98))
        ]),
        from: CGPoint(x: 512, y: 318),
        to: CGPoint(x: 512, y: 674)
    )
    ctx.restoreGState()

    // ---------------------------------------------------------- Status LED dot
    let ledCenter = CGPoint(
        x: faceRect.minX + (small ? 52 : 48),
        y: faceRect.minY + (small ? 50 : 46)
    )
    let ledRadius: CGFloat = small ? 23 : (compact ? 17 : 15)

    if !tiny {
        drawRadial(
            ctx,
            gradient([
                (0.00, rgba(0.10, 0.92, 0.64, small ? 0.42 : 0.62)),
                (0.45, rgba(0.08, 0.86, 0.60, small ? 0.10 : 0.20)),
                (1.00, rgba(0.08, 0.86, 0.60, 0.00))
            ]),
            center: ledCenter,
            radius: ledRadius * 3.4
        )

        let ledPath = CGPath(ellipseIn: CGRect(
            x: ledCenter.x - ledRadius,
            y: ledCenter.y - ledRadius,
            width: ledRadius * 2,
            height: ledRadius * 2
        ), transform: nil)

        ctx.saveGState()
        ctx.addPath(ledPath)
        ctx.clip()
        drawLinear(
            ctx,
            gradient([
                (0.00, hex(0x7BFFD2)),
                (0.42, hex(0x1FD69B)),
                (1.00, hex(0x078A60))
            ]),
            from: CGPoint(x: ledCenter.x, y: ledCenter.y - ledRadius),
            to: CGPoint(x: ledCenter.x, y: ledCenter.y + ledRadius)
        )
        // Tiny specular highlight.
        let hi = CGRect(
            x: ledCenter.x - ledRadius * 0.52,
            y: ledCenter.y - ledRadius * 0.60,
            width: ledRadius * 0.62,
            height: ledRadius * 0.42
        )
        ctx.setFillColor(rgba(1.0, 1.0, 1.0, 0.72))
        ctx.fillEllipse(in: hi)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(ledPath)
        ctx.setLineWidth(1.8)
        ctx.setStrokeColor(rgba(0.02, 0.34, 0.24, 0.50))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // ------------------------------------------------------------- Typography
    let textCenter = CGPoint(x: faceRect.midX, y: faceRect.midY + 6)
    let maxWidth: CGFloat = tiny ? 300 : (small ? 406 : (compact ? 380 : 356))
    let gap: CGFloat = tiny ? 0 : 30

    struct LegendItem {
        let path: CGPath
        let bounds: CGRect
        let topColor: CGColor
        let bottomColor: CGColor
    }

    let hangulFont = font(named: "AppleSDGothicNeo-ExtraBold", size: 184, fallbackWeight: .heavy)
    let latinFont = systemFont(size: 190, weight: .heavy)
    let slashFont = systemFont(size: 150, weight: .bold)

    // At 16px the full legend collapses into noise, so the icon shows a single
    // bold "A" that stays sharp at menu-bar / Finder list scale.
    let rawItems: [(path: CGPath, top: CGColor, bottom: CGColor)]
    if tiny {
        let tinyLatin = systemFont(size: 316, weight: .heavy)
        rawItems = [
            (glyphPath(for: "A", font: tinyLatin), hex(0x0F1730), hex(0x2A3559))
        ]
    } else {
        let slashTop = small || compact ? hex(0x5D6A86) : hex(0x6E7A96)
        let slashBottom = small || compact ? hex(0x4A5670) : hex(0x58647F)
        rawItems = [
            (glyphPath(for: "한", font: hangulFont), hex(0x0F1730), hex(0x2A3559)),
            (glyphPath(for: "/", font: slashFont), slashTop, slashBottom),
            (glyphPath(for: "A", font: latinFont), hex(0x0F1730), hex(0x2A3559))
        ]
    }

    var items: [LegendItem] = []
    for raw in rawItems {
        let bounds = raw.path.boundingBoxOfPath
        if bounds.isNull || bounds.isEmpty { continue }
        items.append(LegendItem(path: raw.path, bounds: bounds, topColor: raw.top, bottomColor: raw.bottom))
    }

    if !items.isEmpty {
        let rawWidth = items.reduce(CGFloat(0)) { $0 + $1.bounds.width } + gap * CGFloat(items.count - 1)
        let scale = min(1.0, maxWidth / rawWidth)

        var combMinY = CGFloat.greatestFiniteMagnitude
        var combMaxY = -CGFloat.greatestFiniteMagnitude
        for item in items {
            combMinY = min(combMinY, item.bounds.minY)
            combMaxY = max(combMaxY, item.bounds.maxY)
        }
        let baselineY = textCenter.y + (combMaxY + combMinY) * 0.5 * scale
        var cursorX = textCenter.x - rawWidth * scale * 0.5

        // Letterpress highlight beneath the legends.
        if !tiny && !small {
            for item in items {
                let drawX = cursorX - item.bounds.minX * scale
                var t = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: drawX, ty: baselineY + 2.6)
                if let placed = item.path.copy(using: &t) {
                    ctx.addPath(placed)
                }
                cursorX += item.bounds.width * scale + gap * scale
            }
            ctx.setFillColor(rgba(1.0, 1.0, 1.0, 0.85))
            ctx.fillPath()
            cursorX = textCenter.x - rawWidth * scale * 0.5
        }

        // Main legend fill with a subtle vertical ink gradient.
        let topY = textCenter.y + combMinY * scale - 6
        let bottomY = textCenter.y + combMaxY * scale + 6
        for item in items {
            let drawX = cursorX - item.bounds.minX * scale
            var t = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: drawX, ty: baselineY)
            let placed = item.path.copy(using: &t)!
            ctx.saveGState()
            ctx.addPath(placed)
            ctx.clip()
            drawLinear(
                ctx,
                gradient([
                    (0.00, item.topColor),
                    (1.00, item.bottomColor)
                ]),
                from: CGPoint(x: 0, y: topY),
                to: CGPoint(x: 0, y: bottomY)
            )
            ctx.restoreGState()
            cursorX += item.bounds.width * scale + gap * scale
        }
    }
}

// MARK: - Rasterization / IO

private func renderIcon(pixelSize: Int) -> CGImage {
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: sRGB,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Unable to create \(pixelSize)px bitmap context")
    }
    ctx.clear(CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldSmoothFonts(false)
    drawIcon(in: ctx, pixelSize: CGFloat(pixelSize))
    guard let image = ctx.makeImage() else {
        fatalError("Unable to render \(pixelSize)px icon")
    }
    return image
}

private func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "CapSnapIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot create PNG destination at \(url.path)"])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "CapSnapIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG at \(url.path)"])
    }
}

// MARK: - Main

private func run() throws {
    let fileManager = FileManager.default
    let scriptURL = URL(fileURLWithPath: #filePath)
    let rootURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    let assetsURL = rootURL.appendingPathComponent("Assets", isDirectory: true)
    try fileManager.createDirectory(at: assetsURL, withIntermediateDirectories: true)

    let iconsetURL = fileManager.temporaryDirectory
        .appendingPathComponent("CapSnap-\(UUID().uuidString).iconset", isDirectory: true)
    try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

    var cleanupDone = false
    func cleanupIconset() {
        guard !cleanupDone else { return }
        cleanupDone = true
        try? fileManager.removeItem(at: iconsetURL)
    }
    defer { cleanupIconset() }

    let entries: [(name: String, pixels: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    var cache: [Int: CGImage] = [:]
    for entry in entries {
        let image: CGImage
        if let cached = cache[entry.pixels] {
            image = cached
        } else {
            image = renderIcon(pixelSize: entry.pixels)
            cache[entry.pixels] = image
        }
        try writePNG(image, to: iconsetURL.appendingPathComponent(entry.name))
    }

    // Preview asset for visual review (512px).
    let preview512 = cache[512] ?? renderIcon(pixelSize: 512)
    try writePNG(preview512, to: assetsURL.appendingPathComponent("AppIcon-512.png"))

    // Build the .icns bundle with iconutil.
    let icnsURL = assetsURL.appendingPathComponent("AppIcon.icns")
    if fileManager.fileExists(atPath: icnsURL.path) {
        try fileManager.removeItem(at: icnsURL)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsURL.path]
    let errPipe = Pipe()
    process.standardError = errPipe
    process.standardOutput = Pipe()
    try process.run()
    process.waitUntilExit()

    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard process.terminationStatus == 0 else {
        throw NSError(domain: "CapSnapIcon", code: Int(process.terminationStatus), userInfo: [
            NSLocalizedDescriptionKey: "iconutil failed (\(process.terminationStatus)): \(errText)"
        ])
    }

    cleanupIconset()
    print("iconutil: success")
    print("generated: \(assetsURL.appendingPathComponent("AppIcon.icns").path)")
    print("generated: \(assetsURL.appendingPathComponent("AppIcon-512.png").path)")
}

do {
    try run()
} catch {
    FileHandle.standardError.write(Data("generate_icon.swift error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
