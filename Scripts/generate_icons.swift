#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

func renderToPNG(
    pixelWidth: Int,
    pixelHeight: Int,
    to path: String,
    draw: (CGContext, CGFloat, CGFloat) -> Void
) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelWidth,
        pixelsHigh: pixelHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create bitmap"])
    }
    rep.size = NSSize(width: pixelWidth, height: pixelHeight)

    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "IconGen", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create NSGraphicsContext"])
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    nsCtx.imageInterpolation = .high
    draw(nsCtx.cgContext, CGFloat(pixelWidth), CGFloat(pixelHeight))
    nsCtx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
}

func drawRadialBlob(ctx: CGContext, center: CGPoint, radius: CGFloat, color: NSColor, alpha: CGFloat) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let c1 = color.withAlphaComponent(alpha).cgColor
    let c2 = color.withAlphaComponent(0.0).cgColor
    guard let grad = CGGradient(colorsSpace: cs, colors: [c1, c2] as CFArray, locations: [0.0, 1.0]) else { return }
    ctx.drawRadialGradient(
        grad,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: radius,
        options: [.drawsAfterEndLocation]
    )
}

func makeShieldPath(centerX cx: CGFloat, topY: CGFloat, bottomY: CGFloat, halfWidth hw: CGFloat) -> CGPath {
    let h = topY - bottomY
    let shoulderY = topY - h * 0.16
    let midY = bottomY + h * 0.42
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx, y: topY))
    p.addLine(to: CGPoint(x: cx + hw, y: shoulderY))
    p.addCurve(
        to: CGPoint(x: cx, y: bottomY),
        control1: CGPoint(x: cx + hw, y: midY),
        control2: CGPoint(x: cx + hw * 0.62, y: bottomY + h * 0.12)
    )
    p.addCurve(
        to: CGPoint(x: cx - hw, y: shoulderY),
        control1: CGPoint(x: cx - hw * 0.62, y: bottomY + h * 0.12),
        control2: CGPoint(x: cx - hw, y: midY)
    )
    p.closeSubpath()
    return p
}

func drawAppIcon1024(ctx: CGContext, width: CGFloat, height: CGFloat) {
    let size = width
    let inset: CGFloat = 96
    let bodyRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius: CGFloat = 190

    // Soft outer macOS icon shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 38, color: NSColor(calibratedRed: 0.25, green: 0.38, blue: 0.72, alpha: 0.28).cgColor)
    let squircle = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)
    NSColor(calibratedRed: 0.231, green: 0.510, blue: 0.965, alpha: 1.0).setFill() // #3B82F6
    squircle.fill()
    ctx.restoreGState()

    // Multi-corner dreamy gradient: Sky Blue #3B82F6, Mint Cyan #10B981 / #34D399, Soft Lilac #8B5CF6
    ctx.saveGState()
    squircle.addClip()

    let skyBlue   = NSColor(calibratedRed: 0.231, green: 0.510, blue: 0.965, alpha: 1.0) // #3B82F6
    let mintCyan  = NSColor(calibratedRed: 0.220, green: 0.875, blue: 0.745, alpha: 1.0) // bright mint cyan
    let emerald   = NSColor(calibratedRed: 0.063, green: 0.725, blue: 0.506, alpha: 1.0) // #10B981
    let softLilac = NSColor(calibratedRed: 0.545, green: 0.361, blue: 0.965, alpha: 1.0) // #8B5CF6

    // Base diagonal Sky Blue -> Soft Lilac
    if let baseGrad = NSGradient(colors: [skyBlue, NSColor(calibratedRed: 0.42, green: 0.56, blue: 0.96, alpha: 1.0), softLilac]) {
        baseGrad.draw(in: bodyRect, angle: -45)
    }

    // Top-right Mint Cyan glow
    drawRadialBlob(ctx: ctx, center: CGPoint(x: 840, y: 840), radius: 560, color: mintCyan, alpha: 0.92)
    drawRadialBlob(ctx: ctx, center: CGPoint(x: 880, y: 880), radius: 360, color: emerald, alpha: 0.45)

    // Bottom-left Mint Cyan glow
    drawRadialBlob(ctx: ctx, center: CGPoint(x: 160, y: 170), radius: 480, color: mintCyan, alpha: 0.88)

    // Top-left Sky Blue reinforcement
    drawRadialBlob(ctx: ctx, center: CGPoint(x: 190, y: 830), radius: 480, color: skyBlue, alpha: 0.85)

    // Bottom-right Soft Lilac glow
    drawRadialBlob(ctx: ctx, center: CGPoint(x: 860, y: 150), radius: 520, color: softLilac, alpha: 0.92)

    // Subtle glossy inner rim
    let innerRim = NSBezierPath(roundedRect: bodyRect.insetBy(dx: 3, dy: 3), xRadius: cornerRadius - 3, yRadius: cornerRadius - 3)
    innerRim.lineWidth = 5
    NSColor.white.withAlphaComponent(0.28).setStroke()
    innerRim.stroke()
    ctx.restoreGState()

    // --- 1. Back Tilted Frosted Document Sheet (tilted right) ---
    ctx.saveGState()
    ctx.translateBy(x: 590, y: 458)
    ctx.rotate(by: -11.5 * .pi / 180.0)

    let backRect = CGRect(x: -165, y: -225, width: 330, height: 445)
    let backPath = NSBezierPath(roundedRect: backRect, xRadius: 46, yRadius: 46)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 8, height: -18), blur: 28, color: NSColor(calibratedRed: 0.12, green: 0.22, blue: 0.48, alpha: 0.22).cgColor)
    if let backGlass = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.50),
        NSColor.white.withAlphaComponent(0.28)
    ]) {
        backGlass.draw(in: backPath, angle: -70)
    }
    ctx.restoreGState()

    backPath.lineWidth = 4
    NSColor.white.withAlphaComponent(0.55).setStroke()
    backPath.stroke()

    // Subtle text lines on the visible right side of the back sheet
    let lineColor = NSColor(calibratedRed: 0.28, green: 0.50, blue: 0.86, alpha: 0.35)
    lineColor.setFill()
    NSBezierPath(roundedRect: NSRect(x: 20, y: 92, width: 108, height: 18), xRadius: 9, yRadius: 9).fill()
    NSBezierPath(roundedRect: NSRect(x: 20, y: 52, width: 92, height: 18), xRadius: 9, yRadius: 9).fill()
    NSBezierPath(roundedRect: NSRect(x: 20, y: 12, width: 72, height: 18), xRadius: 9, yRadius: 9).fill()
    ctx.restoreGState()

    // --- 2. Front Tilted Frosted Clipboard (tilted left) ---
    ctx.saveGState()
    ctx.translateBy(x: 472, y: 486)
    ctx.rotate(by: 11.5 * .pi / 180.0)

    let frontRect = CGRect(x: -185, y: -242, width: 370, height: 478)
    let frontPath = NSBezierPath(roundedRect: frontRect, xRadius: 50, yRadius: 50)

    // Frosted glass body with soft shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: -6, height: -20), blur: 34, color: NSColor(calibratedRed: 0.14, green: 0.24, blue: 0.52, alpha: 0.26).cgColor)
    if let frontGlass = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.76),
        NSColor(calibratedRed: 0.92, green: 0.96, blue: 1.0, alpha: 0.56),
        NSColor.white.withAlphaComponent(0.64)
    ]) {
        frontGlass.draw(in: frontPath, angle: -65)
    }
    ctx.restoreGState()

    // Frosted glass border highlight
    frontPath.lineWidth = 6
    NSColor.white.withAlphaComponent(0.82).setStroke()
    frontPath.stroke()

    // Top Clipboard Clip (rounded pill + arch with pinhole)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 16, color: NSColor(calibratedRed: 0.18, green: 0.30, blue: 0.60, alpha: 0.20).cgColor)

    let clipBase = NSBezierPath(roundedRect: NSRect(x: -88, y: 202, width: 176, height: 62), xRadius: 24, yRadius: 24)
    let clipArch = NSBezierPath(ovalIn: NSRect(x: -44, y: 238, width: 88, height: 74))

    if let clipGrad = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.95),
        NSColor(calibratedRed: 0.85, green: 0.92, blue: 0.99, alpha: 0.88)
    ]) {
        clipGrad.draw(in: clipArch, angle: -90)
        clipGrad.draw(in: clipBase, angle: -90)
    }
    clipBase.lineWidth = 4
    NSColor.white.withAlphaComponent(0.92).setStroke()
    clipBase.stroke()
    ctx.restoreGState()

    // Pinhole inside clip arch
    let hole = NSBezierPath(ovalIn: NSRect(x: -16, y: 264, width: 32, height: 32))
    NSColor(calibratedRed: 0.34, green: 0.56, blue: 0.94, alpha: 0.68).setFill()
    hole.fill()

    // --- 3. Frosted Glass Shield Emblem centered on Front Clipboard ---
    let shieldCG = makeShieldPath(centerX: 0, topY: 122, bottomY: -124, halfWidth: 108)
    let shieldPath = NSBezierPath()
    // Build NSBezierPath matching shieldCG for gradient fill
    shieldPath.move(to: NSPoint(x: 0, y: 122))
    shieldPath.line(to: NSPoint(x: 108, y: 83))
    shieldPath.curve(to: NSPoint(x: 0, y: -124), controlPoint1: NSPoint(x: 108, y: -21), controlPoint2: NSPoint(x: 67, y: -94))
    shieldPath.curve(to: NSPoint(x: -108, y: 83), controlPoint1: NSPoint(x: -67, y: -94), controlPoint2: NSPoint(x: -108, y: -21))
    shieldPath.close()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: NSColor(calibratedRed: 0.20, green: 0.36, blue: 0.68, alpha: 0.22).cgColor)
    if let shieldFill = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.55),
        NSColor(calibratedRed: 0.78, green: 0.88, blue: 0.99, alpha: 0.35)
    ]) {
        shieldFill.draw(in: shieldPath, angle: -75)
    }
    ctx.restoreGState()

    // Crisp luminous white shield stroke
    ctx.saveGState()
    ctx.addPath(shieldCG)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    ctx.setLineWidth(16)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle pearl dot in center of shield
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: NSColor(calibratedRed: 0.20, green: 0.36, blue: 0.68, alpha: 0.22).cgColor)
    let pearl = NSBezierPath(ovalIn: NSRect(x: -28, y: -28, width: 56, height: 56))
    if let pearlGrad = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.98),
        NSColor(calibratedRed: 0.82, green: 0.90, blue: 0.99, alpha: 0.90)
    ]) {
        pearlGrad.draw(in: pearl, angle: -60)
    }
    ctx.restoreGState()

    ctx.restoreGState() // end front clipboard transform
}

enum MenuBarVariant {
    case active   // Clipboard + shield + 2 monitoring waves (middle icon in design sheet)
    case paused   // Clipboard + shield, no waves (left icon in design sheet)
    case alert    // Clipboard + filled exclamation triangle (right icon in design sheet)
}

func drawMenuBarIcon(ctx: CGContext, variant: MenuBarVariant, scale: CGFloat) {
    let s = scale
    let black = NSColor.black.cgColor

    ctx.saveGState()
    ctx.setStrokeColor(black)
    ctx.setFillColor(black)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Minimalist clipboard body (left-aligned to leave clean room for bottom-right badge & top-right waves)
    // Open path around bottom-right so badge sits cleanly without overlapping lines
    let left: CGFloat = 2.4 * s
    let right: CGFloat = 12.2 * s
    let top: CGFloat = 14.2 * s
    let bottom: CGFloat = 2.6 * s
    let r: CGFloat = 1.6 * s

    let board = CGMutablePath()
    // Start near top-left clip gap -> go left -> down -> right -> stop before badge
    board.move(to: CGPoint(x: 5.3 * s, y: top))
    board.addLine(to: CGPoint(x: left + r, y: top))
    board.addQuadCurve(to: CGPoint(x: left, y: top - r), control: CGPoint(x: left, y: top))
    board.addLine(to: CGPoint(x: left, y: bottom + r))
    board.addQuadCurve(to: CGPoint(x: left + r, y: bottom), control: CGPoint(x: left, y: bottom))
    board.addLine(to: CGPoint(x: 8.2 * s, y: bottom))

    // Right side from clip gap down to badge top
    board.move(to: CGPoint(x: 9.3 * s, y: top))
    board.addLine(to: CGPoint(x: right - r, y: top))
    board.addQuadCurve(to: CGPoint(x: right, y: top - r), control: CGPoint(x: right, y: top))
    board.addLine(to: CGPoint(x: right, y: 9.2 * s))

    ctx.addPath(board)
    ctx.setLineWidth(1.4 * s)
    ctx.strokePath()

    // Clipboard top clip clasp
    let clipRect = CGRect(x: 5.3 * s, y: 13.0 * s, width: 4.0 * s, height: 2.6 * s)
    let clipPath = CGPath(roundedRect: clipRect, cornerWidth: 1.0 * s, cornerHeight: 1.0 * s, transform: nil)
    ctx.addPath(clipPath)
    ctx.setLineWidth(1.3 * s)
    ctx.strokePath()

    switch variant {
    case .active, .paused:
        // Small shield badge at bottom-right
        let badge = makeShieldPath(centerX: 12.6 * s, topY: 8.2 * s, bottomY: 1.8 * s, halfWidth: 2.9 * s)
        ctx.addPath(badge)
        ctx.setLineWidth(1.35 * s)
        ctx.strokePath()

        if variant == .active {
            // Two monitoring signal waves at top-right (matching design sheet middle icon)
            let wave1 = CGMutablePath()
            wave1.addArc(center: CGPoint(x: 12.6 * s, y: 13.4 * s), radius: 2.1 * s, startAngle: 0.05, endAngle: .pi * 0.48, clockwise: false)
            ctx.addPath(wave1)
            ctx.setLineWidth(1.2 * s)
            ctx.strokePath()

            let wave2 = CGMutablePath()
            wave2.addArc(center: CGPoint(x: 12.6 * s, y: 13.4 * s), radius: 4.0 * s, startAngle: 0.02, endAngle: .pi * 0.48, clockwise: false)
            ctx.addPath(wave2)
            ctx.setLineWidth(1.2 * s)
            ctx.strokePath()
        }

    case .alert:
        // Filled warning triangle at bottom-right with cutout '!' (matching design sheet right icon)
        let tri = CGMutablePath()
        tri.move(to: CGPoint(x: 12.7 * s, y: 8.5 * s))
        tri.addLine(to: CGPoint(x: 16.4 * s, y: 1.9 * s))
        tri.addLine(to: CGPoint(x: 9.0 * s, y: 1.9 * s))
        tri.closeSubpath()

        ctx.addPath(tri)
        ctx.fillPath()
        ctx.addPath(tri)
        ctx.setLineWidth(0.9 * s)
        ctx.strokePath()

        // Clear/cutout exclamation mark inside triangle so it works in both Light & Dark template modes
        ctx.setBlendMode(.clear)
        ctx.fill(CGRect(x: 12.15 * s, y: 4.3 * s, width: 1.1 * s, height: 2.5 * s))
        ctx.fillEllipse(in: CGRect(x: 12.15 * s, y: 2.6 * s, width: 1.1 * s, height: 1.1 * s))
        ctx.setBlendMode(.normal)
    }

    ctx.restoreGState()
}

func buildICNS(outputDir: String, fromMasterPNG masterPath: String, outputICNS: String) throws {
    let fm = FileManager.default
    let tmpDir = "\(outputDir)/.icns_tmp"
    try? fm.removeItem(atPath: tmpDir)
    try fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: tmpDir) }

    let chunksSpec: [(String, Int)] = [
        ("icp4", 16),
        ("icp5", 32),
        ("ic11", 32),
        ("icp6", 64),
        ("ic12", 64),
        ("ic07", 128),
        ("ic08", 256),
        ("ic13", 256),
        ("ic09", 512),
        ("ic14", 512),
        ("ic10", 1024)
    ]

    var pngCache: [Int: Data] = [:]
    for px in Set(chunksSpec.map { $0.1 }).sorted() {
        let outFile = "\(tmpDir)/icon_\(px).png"
        let sipsProc = Process()
        sipsProc.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        sipsProc.arguments = ["-s", "format", "png", "-z", "\(px)", "\(px)", masterPath, "--out", outFile]
        sipsProc.standardOutput = Pipe()
        sipsProc.standardError = Pipe()
        try sipsProc.run()
        sipsProc.waitUntilExit()
        guard sipsProc.terminationStatus == 0 else {
            throw NSError(domain: "IconGen", code: 4, userInfo: [NSLocalizedDescriptionKey: "sips failed for \(px)px"])
        }
        pngCache[px] = try Data(contentsOf: URL(fileURLWithPath: outFile))
    }

    var body = Data()
    for (fourCC, px) in chunksSpec {
        guard let pngData = pngCache[px] else { continue }
        body.append(contentsOf: fourCC.utf8)
        var chunkLen = UInt32(8 + pngData.count).bigEndian
        withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
        body.append(pngData)
    }

    var icnsData = Data("icns".utf8)
    var totalLen = UInt32(8 + body.count).bigEndian
    withUnsafeBytes(of: &totalLen) { icnsData.append(contentsOf: $0) }
    icnsData.append(body)

    try icnsData.write(to: URL(fileURLWithPath: outputICNS), options: .atomic)
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    let outputDir = args.first ?? "Resources/Icons"
    let forceMaster = args.contains("--force-master")
    let fm = FileManager.default
    try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

    let masterPath = "\(outputDir)/AppIcon-1024.png"
    if forceMaster || !fm.fileExists(atPath: masterPath) {
        try renderToPNG(pixelWidth: 1024, pixelHeight: 1024, to: masterPath) { ctx, w, h in
            drawAppIcon1024(ctx: ctx, width: w, height: h)
        }
        print("Generated \(masterPath)")
    } else {
        print("Using existing master icon: \(masterPath)")
    }

    let icnsPath = "\(outputDir)/AppIcon.icns"
    try buildICNS(outputDir: outputDir, fromMasterPNG: masterPath, outputICNS: icnsPath)
    print("Generated \(icnsPath)")

    let variants: [(String, MenuBarVariant)] = [
        ("menubar_active", .active),
        ("menubar_paused", .paused),
        ("menubar_alert", .alert)
    ]
    for (name, variant) in variants {
        try renderToPNG(pixelWidth: 18, pixelHeight: 18, to: "\(outputDir)/\(name).png") { ctx, _, _ in
            drawMenuBarIcon(ctx: ctx, variant: variant, scale: 1)
        }
        try renderToPNG(pixelWidth: 36, pixelHeight: 36, to: "\(outputDir)/\(name)@2x.png") { ctx, _, _ in
            drawMenuBarIcon(ctx: ctx, variant: variant, scale: 2)
        }
        print("Generated \(outputDir)/\(name).png & @2x.png")
    }
} catch {
    fputs("Icon generation failed: \(error)\n", stderr)
    exit(1)
}
