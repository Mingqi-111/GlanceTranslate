import Foundation
import AppKit
import CoreGraphics

/// Generates an Apple HIG compliant macOS squircle AppIcon (1024x1024) for GlanceTranslate.
func drawGlanceTranslateIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    guard let ctx = NSGraphicsContext.current?.cgContext else { return image }
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Scale coordinate system to 1024x1024 logical canvas
    let scale = size / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // 1. macOS squircle safe-area (824x824 centered at 100,100)
    let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = NSBezierPath(roundedRect: iconRect, xRadius: 185, yRadius: 185).cgPath

    // Ambient drop shadow under squircle (neutral subtle shadow, zero blue halo)
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12),
        blur: 20,
        color: CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 0.0, 0.22])
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.12, 0.35, 0.96, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle for background layers
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // 2. Rich diagonal sapphire -> royal blue -> bright cyan glass gradient
    let bgColors = [
        CGColor(colorSpace: colorSpace, components: [0.10, 0.22, 0.88, 1.0])!, // Deep indigo-blue (bottom-left)
        CGColor(colorSpace: colorSpace, components: [0.15, 0.45, 0.98, 1.0])!, // Vibrant royal blue (mid)
        CGColor(colorSpace: colorSpace, components: [0.08, 0.72, 0.99, 1.0])!, // Bright sky cyan (top-right)
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: 110, y: 110),
            end: CGPoint(x: 910, y: 920),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Subtle top-right luminous glow (startRadius = 0 so no center dot artifact)
    let glowColors = [
        CGColor(colorSpace: colorSpace, components: [0.80, 0.97, 1.0, 0.32])!,
        CGColor(colorSpace: colorSpace, components: [0.55, 0.90, 1.0, 0.0])!,
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: 820, y: 860),
            startRadius: 0,
            endCenter: CGPoint(x: 800, y: 830),
            endRadius: 500,
            options: [.drawsAfterEndLocation]
        )
    }

    // Ultra-fine inner specular rim highlight
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.22])!)
    ctx.setLineWidth(4)
    ctx.strokePath()

    // 3. Back translucent glass card (top-left, holds bold white "A")
    let backRect = CGRect(x: 206, y: 454, width: 356, height: 356)
    let backPath = NSBezierPath(roundedRect: backRect, xRadius: 78, yRadius: 78).cgPath

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -10),
        blur: 24,
        color: CGColor(colorSpace: colorSpace, components: [0.04, 0.14, 0.55, 0.24])
    )
    ctx.addPath(backPath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.22])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Glass card border & gentle top gradient sheen
    ctx.saveGState()
    ctx.addPath(backPath)
    ctx.clip()
    let glassSheen = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.26])!,
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.04])!,
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: glassSheen, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            g,
            start: CGPoint(x: backRect.midX, y: backRect.maxY),
            end: CGPoint(x: backRect.midX, y: backRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.addPath(backPath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.44])!)
    ctx.setLineWidth(4.5)
    ctx.strokePath()

    // Draw bold crisp "A" inside back card
    let aFont = NSFont.systemFont(ofSize: 222, weight: .bold)
    drawCenteredText(
        "A",
        font: aFont,
        color: NSColor(calibratedWhite: 1.0, alpha: 0.96),
        in: backRect,
        yOffset: 4
    )

    // 4. Subtle directional transfer arrows (top-right & bottom-left arcs connecting A -> 译)
    drawCurvedArrow(
        ctx: ctx,
        start: CGPoint(x: 616, y: 742),
        control: CGPoint(x: 730, y: 734),
        end: CGPoint(x: 756, y: 632),
        color: CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.88])!
    )

    // Small terminal/CS accent dot in bottom-left negative space (subtle visual balance)
    drawCurvedArrow(
        ctx: ctx,
        start: CGPoint(x: 404, y: 286),
        control: CGPoint(x: 294, y: 296),
        end: CGPoint(x: 274, y: 394),
        color: CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.50])!
    )

    // 5. Front elevated pure white HUD card (bottom-right, holds crisp royal-blue "译")
    let frontRect = CGRect(x: 454, y: 204, width: 374, height: 374)
    let frontPath = NSBezierPath(roundedRect: frontRect, xRadius: 84, yRadius: 84).cgPath

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: -6, height: -18),
        blur: 36,
        color: CGColor(colorSpace: colorSpace, components: [0.04, 0.12, 0.48, 0.36])
    )
    ctx.addPath(frontPath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // Subtle cool-white gradient on front card
    ctx.saveGState()
    ctx.addPath(frontPath)
    ctx.clip()
    let cardColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.93, 0.96, 1.0, 1.0])!,
    ] as CFArray
    if let cg = CGGradient(colorsSpace: colorSpace, colors: cardColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            cg,
            start: CGPoint(x: frontRect.midX, y: frontRect.maxY),
            end: CGPoint(x: frontRect.midX, y: frontRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Draw crisp bold "译" inside front card
    let zhFont = NSFont(name: "PingFangSC-Semibold", size: 226)
        ?? NSFont.systemFont(ofSize: 226, weight: .semibold)
    drawCenteredText(
        "译",
        font: zhFont,
        color: NSColor(calibratedRed: 0.10, green: 0.34, blue: 0.93, alpha: 1.0),
        in: frontRect,
        yOffset: 6
    )

    ctx.restoreGState() // End squircle clip

    return image
}

func drawCenteredText(_ text: String, font: NSFont, color: NSColor, in rect: CGRect, yOffset: CGFloat = 0) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
    ]
    let attrStr = NSAttributedString(string: text, attributes: attrs)
    let line = CTLineCreateWithAttributedString(attrStr)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

    let drawX = rect.midX - bounds.midX
    let drawY = rect.midY - bounds.midY + yOffset

    if let ctx = NSGraphicsContext.current?.cgContext {
        ctx.saveGState()
        ctx.textPosition = CGPoint(x: drawX, y: drawY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

func drawCurvedArrow(ctx: CGContext, start: CGPoint, control: CGPoint, end: CGPoint, color: CGColor) {
    ctx.saveGState()
    ctx.setStrokeColor(color)
    ctx.setLineWidth(17)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    ctx.beginPath()
    ctx.move(to: start)
    ctx.addQuadCurve(to: end, control: control)
    ctx.strokePath()

    // Compute tangent at curve end for clean arrowhead
    let dx = end.x - control.x
    let dy = end.y - control.y
    let angle = atan2(dy, dx)
    let headLen: CGFloat = 34
    let spread: CGFloat = 0.65

    let p1 = CGPoint(
        x: end.x - headLen * cos(angle - spread),
        y: end.y - headLen * sin(angle - spread)
    )
    let p2 = CGPoint(
        x: end.x - headLen * cos(angle + spread),
        y: end.y - headLen * sin(angle + spread)
    )

    ctx.beginPath()
    ctx.move(to: p1)
    ctx.addLine(to: end)
    ctx.addLine(to: p2)
    ctx.strokePath()
    ctx.restoreGState()
}

func savePNG(_ image: NSImage, size: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    try data.write(to: url)
}

extension NSBezierPath {
    var cgPath: CGPath {
        let path = CGMutablePath()
        var points = [CGPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &points) {
            case .moveTo:
                path.move(to: points[0])
            case .lineTo:
                path.addLine(to: points[0])
            case .curveTo, .cubicCurveTo:
                path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo:
                path.addQuadCurve(to: points[1], control: points[0])
            case .closePath:
                path.closeSubpath()
            @unknown default:
                break
            }
        }
        return path
    }
}

@main
struct IconGeneratorMain {
    static func main() throws {
        let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
        let iconsetDir = outDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

        let master = drawGlanceTranslateIcon(size: 1024)
        let previewURL = outDir.appendingPathComponent("AppIcon_preview.png")
        try savePNG(master, size: 1024, to: previewURL)

        let specs: [(String, Int)] = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024),
        ]

        for (name, px) in specs {
            let rendered = drawGlanceTranslateIcon(size: CGFloat(px))
            try savePNG(rendered, size: px, to: iconsetDir.appendingPathComponent(name))
        }
        print("✅ Generated iconset and preview at \(outDir.path)")
    }
}
