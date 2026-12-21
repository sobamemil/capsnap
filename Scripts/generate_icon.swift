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

// MARK: - Vector symbol helpers

/// Draws the macOS Caps Lock symbol (⇪) centered at `center` in y-down design space.
/// When `filled` is true, renders a bold solid silhouette tailored for 16px legibility.
/// When `filled` is false, renders a crisp outlined arrow with a rounded horizontal bar underneath.
private func drawCapsLockSymbol(
    in ctx: CGContext,
    center: CGPoint,
    width: CGFloat,
    arrowHeight: CGFloat,
    gap: CGFloat,
    barHeight: CGFloat,
    lineWidth: CGFloat,
    color: CGColor,
    filled: Bool
) {
    let totalHeight = arrowHeight + gap + barHeight
    let topY = center.y - totalHeight * 0.5
    let cx = center.x

    ctx.saveGState()
    defer { ctx.restoreGState() }

    if filled {
        let arrowBottom = topY + arrowHeight
        let shoulderY = topY + arrowHeight * 0.62
        let headHalfW = width * 0.5
        let stemHalfW = width * 0.245

        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: cx, y: topY))
        arrow.addLine(to: CGPoint(x: cx + headHalfW, y: shoulderY))
        arrow.addLine(to: CGPoint(x: cx + stemHalfW, y: shoulderY))
        arrow.addLine(to: CGPoint(x: cx + stemHalfW, y: arrowBottom))
        arrow.addLine(to: CGPoint(x: cx - stemHalfW, y: arrowBottom))
        arrow.addLine(to: CGPoint(x: cx - stemHalfW, y: shoulderY))
        arrow.addLine(to: CGPoint(x: cx - headHalfW, y: shoulderY))
        arrow.closeSubpath()

        let barWidth = width * 0.64
        let barRect = CGRect(
            x: cx - barWidth * 0.5,
            y: topY + arrowHeight + gap,
            width: barWidth,
            height: barHeight
        )
        let barPath = roundedRectPath(barRect, radius: min(barHeight * 0.45, barWidth * 0.25))

        ctx.setFillColor(color)
        ctx.addPath(arrow)
        ctx.fillPath()
        ctx.addPath(barPath)
        ctx.fillPath()
    } else {
        let inset = lineWidth * 0.5
        let arrowTop = topY + inset
        let arrowBottom = topY + arrowHeight - inset
        let headHalfW = width * 0.5 - inset
        let stemHalfW = width * 0.195
        let shoulderY = arrowTop + (arrowBottom - arrowTop) * 0.58

        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: cx, y: arrowTop))
        arrow.addLine(to: CGPoint(x: cx + headHalfW, y: shoulderY))
        arrow.addLine(to: CGPoint(x: cx + stemHalfW, y: shoulderY))
        arrow.addLine(to: CGPoint(x: cx + stemHalfW, y: arrowBottom))
        arrow.addLine(to: CGPoint(x: cx - stemHalfW, y: arrowBottom))
        arrow.addLine(to: CGPoint(x: cx - stemHalfW, y: shoulderY))
        arrow.addLine(to: CGPoint(x: cx - headHalfW, y: shoulderY))
        arrow.closeSubpath()

        let barCenterY = topY + arrowHeight + gap + barHeight * 0.5
        let barHalfSpan = stemHalfW + 3.0

        ctx.setStrokeColor(color)
        ctx.setLineWidth(lineWidth)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)

        ctx.addPath(arrow)
        ctx.strokePath()

        ctx.move(to: CGPoint(x: cx - barHalfSpan, y: barCenterY))
        ctx.addLine(to: CGPoint(x: cx + barHalfSpan, y: barCenterY))
        ctx.strokePath()
    }
}

// MARK: - Icon renderer (design space 1024 x 1024, origin top-left, y down)

private func drawIcon(in ctx: CGContext, pixelSize: CGFloat) {
    let tiny = pixelSize <= 16.5
    let small = pixelSize <= 32.5
    let compact = pixelSize <= 64.5
    let pxScale = pixelSize / 1024.0

    ctx.saveGState()
    ctx.translateBy(x: 0, y: pixelSize)
    ctx.scaleBy(x: pxScale, y: -pxScale)
    defer { ctx.restoreGState() }

    // --------------------------------------------------------- 1. Silhouette
    let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = squirclePath(in: bodyRect, n: 5.0)

    // Restrained macOS standard drop shadow.
    // CGContext shadow offset/blur are evaluated in default (unflipped y-up) user space,
    // so negative height casts downward and values are scaled to output pixels.
    let shadowOffsetY = (tiny ? 6.0 : 14.0) * pxScale
    let shadowBlur = (tiny ? 10.0 : 28.0) * pxScale
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -shadowOffsetY),
        blur: shadowBlur,
        color: rgba(0, 0, 0, tiny ? 0.24 : 0.18)
    )
    ctx.addPath(bodyPath)
    ctx.setFillColor(hex(0xF3F3F6))
    ctx.fillPath()
    ctx.restoreGState()

    // ----------------------------------------------- 2. Background surface
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()

    // 100% achromatic matte aluminum white vertical natural-light gradient.
    drawLinear(
        ctx,
        gradient([
            (0.00, hex(0xFAFAFC)),
            (0.55, hex(0xF3F3F6)),
            (1.00, hex(0xE8E8ED))
        ]),
        from: CGPoint(x: 512, y: 100),
        to: CGPoint(x: 512, y: 924)
    )

    // Subtle inner top rim highlight (inset 2, lineWidth 2).
    let innerTopRim = squirclePath(in: insetRect(bodyRect, by: 2), n: 5.0)
    ctx.saveGState()
    ctx.setLineWidth(2.0)
    ctx.addPath(innerTopRim)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    drawLinear(
        ctx,
        gradient([
            (0.00, rgba(1, 1, 1, 0.90)),
            (0.50, rgba(1, 1, 1, 0.0))
        ]),
        from: CGPoint(x: 512, y: 102),
        to: CGPoint(x: 512, y: 922)
    )
    ctx.restoreGState()

    // ------------------------------------- 3. Inner 2D key surface hairline
    if pixelSize >= 63.5 {
        let innerRect = insetRect(bodyRect, by: 54)
        let innerPath = squirclePath(in: innerRect, n: 5.0)

        // Flat subtle surface fill.
        ctx.saveGState()
        ctx.addPath(innerPath)
        ctx.clip()
        drawLinear(
            ctx,
            gradient([
                (0.00, hex(0xFDFDFE)),
                (1.00, hex(0xF4F4F7))
            ]),
            from: CGPoint(x: 512, y: innerRect.minY),
            to: CGPoint(x: 512, y: innerRect.maxY)
        )
        ctx.restoreGState()

        // Delicate 1.5px bottom bounce light hugging the lower groove.
        var bounceTransform = CGAffineTransform(translationX: 0, y: 1.5)
        if let bouncePath = innerPath.copy(using: &bounceTransform) {
            ctx.saveGState()
            ctx.setLineWidth(1.5)
            ctx.addPath(bouncePath)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
            drawLinear(
                ctx,
                gradient([
                    (0.00, rgba(1, 1, 1, 0.0)),
                    (0.75, rgba(1, 1, 1, 0.0)),
                    (1.00, rgba(1, 1, 1, 0.72))
                ]),
                from: CGPoint(x: 512, y: innerRect.midY),
                to: CGPoint(x: 512, y: innerRect.maxY + 2.0)
            )
            ctx.restoreGState()
        }

        // Single hairline border.
        ctx.saveGState()
        ctx.addPath(innerPath)
        ctx.setLineWidth(2.0)
        ctx.setStrokeColor(rgba(0, 0, 0, 0.065))
        ctx.strokePath()
        ctx.restoreGState()
    }

    ctx.restoreGState() // end bodyPath clip

    // Outer hairline border for contrast against light surfaces.
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.setLineWidth(tiny ? 16.0 : (small ? 8.0 : 2.5))
    ctx.setStrokeColor(rgba(0, 0, 0, 0.12))
    ctx.strokePath()
    ctx.restoreGState()

    // ----------------------------------------- 4. Caps Lock symbol & 5. Type
    let inkColor = hex(0x18181B)

    if tiny {
        // 16px: Standalone bold geometric ⇪ silhouette centered on the tile.
        drawCapsLockSymbol(
            in: ctx,
            center: CGPoint(x: 512, y: 512),
            width: 430,
            arrowHeight: 310,
            gap: 64,
            barHeight: 86,
            lineWidth: 56,
            color: inkColor,
            filled: true
        )
        return
    }

    if !small {
        // 64px–1024px: Subtle vector ⇪ in the upper-left corner of innerRect.
        drawCapsLockSymbol(
            in: ctx,
            center: CGPoint(x: 256, y: 258),
            width: 58,
            arrowHeight: 46,
            gap: 11,
            barHeight: 9,
            lineWidth: compact ? 11.0 : 8.5,
            color: hex(0x86868B),
            filled: false
        )
    }

    // Swiss monochrome hero typography: "한 | A"
    let hangulFont = font(named: "AppleSDGothicNeo-Bold", size: 240, fallbackWeight: .bold)
    let latinFont = systemFont(size: 248, weight: .bold)

    let hangulPath = glyphPath(for: "한", font: hangulFont)
    let latinPath = glyphPath(for: "A", font: latinFont)

    let hangulBounds = hangulPath.boundingBoxOfPath
    let latinBounds = latinPath.boundingBoxOfPath
    guard !hangulBounds.isNull, !hangulBounds.isEmpty,
          !latinBounds.isNull, !latinBounds.isEmpty else {
        return
    }

    // Optically match "A" height to 0.94× the height of "한".
    let refHeight = hangulBounds.height
    let latinOptScale = (refHeight * 0.94) / latinBounds.height
    let hangulWidth = hangulBounds.width
    let latinWidth = latinBounds.width * latinOptScale

    let dividerWidth: CGFloat = small ? 16.0 : (compact ? 13.0 : 10.0)
    let dividerHeight: CGFloat = refHeight * 0.76
    let gap: CGFloat = small ? 36.0 : 44.0
    let maxWidth: CGFloat = small ? 620.0 : 520.0
    let centerY: CGFloat = small ? 512.0 : 556.0
    let centerX: CGFloat = 512.0

    let rawWidth = hangulWidth + gap + dividerWidth + gap + latinWidth
    // For 32px, scale up to fill maxWidth; for 64px+, preserve native size unless wider than maxWidth.
    let scale = small ? (maxWidth / rawWidth) : min(1.0, maxWidth / rawWidth)

    let totalWidth = rawWidth * scale
    let startX = centerX - totalWidth * 0.5

    // Place "한" centered vertically at centerY.
    let hangulTargetX = startX
    var hangulTransform = CGAffineTransform(
        a: scale, b: 0,
        c: 0, d: -scale,
        tx: hangulTargetX - hangulBounds.minX * scale,
        ty: centerY + hangulBounds.midY * scale
    )
    if let placedHangul = hangulPath.copy(using: &hangulTransform) {
        ctx.saveGState()
        ctx.addPath(placedHangul)
        ctx.setFillColor(inkColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Place vertical hairline divider centered vertically at centerY.
    let dividerX = startX + (hangulWidth + gap) * scale
    let scaledDivW = dividerWidth * scale
    let scaledDivH = dividerHeight * scale
    let dividerRect = CGRect(
        x: dividerX,
        y: centerY - scaledDivH * 0.5,
        width: scaledDivW,
        height: scaledDivH
    )
    ctx.saveGState()
    ctx.addPath(roundedRectPath(dividerRect, radius: scaledDivW * 0.5))
    ctx.setFillColor(hex(0xC7C7CC))
    ctx.fillPath()
    ctx.restoreGState()

    // Place "A" centered vertically at centerY (exact midY alignment with "한").
    let latinTotalScale = latinOptScale * scale
    let latinTargetX = dividerX + (dividerWidth + gap) * scale
    var latinTransform = CGAffineTransform(
        a: latinTotalScale, b: 0,
        c: 0, d: -latinTotalScale,
        tx: latinTargetX - latinBounds.minX * latinTotalScale,
        ty: centerY + latinBounds.midY * latinTotalScale
    )
    if let placedLatin = latinPath.copy(using: &latinTransform) {
        ctx.saveGState()
        ctx.addPath(placedLatin)
        ctx.setFillColor(inkColor)
        ctx.fillPath()
        ctx.restoreGState()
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
