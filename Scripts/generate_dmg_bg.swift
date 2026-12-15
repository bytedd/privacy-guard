#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_dmg_bg.swift <output_png_path>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let width: CGFloat = 640
let height: CGFloat = 400
let scale: CGFloat = 2.0

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(width * scale),
    pixelsHigh: Int(height * scale),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: width, height: height)

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
ctx.imageInterpolation = .high
ctx.shouldAntialias = true

// 1. Clean subtle macOS light gradient background
let bgGradient = NSGradient(
    starting: NSColor(calibratedRed: 0.985, green: 0.99, blue: 1.0, alpha: 1.0),
    ending: NSColor(calibratedRed: 0.94, green: 0.955, blue: 0.975, alpha: 1.0)
)!
bgGradient.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

// 2. Subtle top brand title + bilingual instruction
let titleStr = "PrivacyGuard" as NSString
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
    .foregroundColor: NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.18, alpha: 1.0)
]
let titleSize = titleStr.size(withAttributes: titleAttrs)
titleStr.draw(at: NSPoint(x: (width - titleSize.width) / 2, y: height - 58), withAttributes: titleAttrs)

let subStr = "Drag PrivacyGuard to Applications  ·  将左侧应用拖入右侧文件夹即可安装" as NSString
let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
    .foregroundColor: NSColor(calibratedRed: 0.40, green: 0.46, blue: 0.54, alpha: 1.0)
]
let subSize = subStr.size(withAttributes: subAttrs)
subStr.draw(at: NSPoint(x: (width - subSize.width) / 2, y: height - 82), withAttributes: subAttrs)

// 3. Soft drop-target subtle rings behind left (175, 195) and right (465, 195) icons
// Note: CoreGraphics y=0 is bottom, Finder y=0 is top.
// Finder icon y=215 in a 400pt window corresponds to CoreGraphics y = 400 - 215 = 185.
let iconCenterY: CGFloat = 192
for cx in [CGFloat(175), CGFloat(465)] {
    let ringRect = NSRect(x: cx - 68, y: iconCenterY - 68, width: 136, height: 136)
    let ringPath = NSBezierPath(roundedRect: ringRect, xRadius: 28, yRadius: 28)
    NSColor.white.withAlphaComponent(0.70).setFill()
    ringPath.fill()
    NSColor(calibratedRed: 0.78, green: 0.83, blue: 0.90, alpha: 0.55).setStroke()
    ringPath.lineWidth = 1.0
    ringPath.stroke()
}

// 4. Clean minimalist arrow pointing left -> right in the center
let arrowY = iconCenterY
let arrowStartX: CGFloat = 278
let arrowEndX: CGFloat = 362
let arrowColor = NSColor(calibratedRed: 0.23, green: 0.51, blue: 0.96, alpha: 0.85)

let shaft = NSBezierPath()
shaft.move(to: NSPoint(x: arrowStartX, y: arrowY))
shaft.line(to: NSPoint(x: arrowEndX - 6, y: arrowY))
shaft.lineWidth = 3.2
shaft.lineCapStyle = .round
arrowColor.setStroke()
shaft.stroke()

let head = NSBezierPath()
head.move(to: NSPoint(x: arrowEndX - 16, y: arrowY + 11))
head.line(to: NSPoint(x: arrowEndX, y: arrowY))
head.line(to: NSPoint(x: arrowEndX - 16, y: arrowY - 11))
head.lineWidth = 3.2
head.lineCapStyle = .round
head.lineJoinStyle = .round
arrowColor.setStroke()
head.stroke()

// 5. Subtle footer note
let footStr = "100% Local · Zero Network · macOS 13.0+ (Apple Silicon)" as NSString
let footAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 11, weight: .medium),
    .foregroundColor: NSColor(calibratedRed: 0.52, green: 0.58, blue: 0.65, alpha: 1.0)
]
let footSize = footStr.size(withAttributes: footAttrs)
footStr.draw(at: NSPoint(x: (width - footSize.width) / 2, y: 26), withAttributes: footAttrs)

NSGraphicsContext.restoreGraphicsState()

try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
if let pngData = rep.representation(using: .png, properties: [:]) {
    try pngData.write(to: outputURL)
    print("Generated DMG background: \(outputURL.path)")
} else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
