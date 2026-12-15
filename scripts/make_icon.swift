#!/usr/bin/env swift
// Draws Mirandro's app icon (1024x1024 PNG) using only AppKit/CoreGraphics.
// Usage: swift scripts/make_icon.swift <output.png>

import AppKit
import CoreGraphics

let canvas: CGFloat = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"

guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil,
        width: Int(canvas),
        height: Int(canvas),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else {
    fatalError("Unable to create drawing context")
}

context.setShouldAntialias(true)
context.interpolationQuality = .high

// Use a top-left origin so the geometry reads naturally.
context.translateBy(x: 0, y: canvas)
context.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    let red = CGFloat((hex >> 16) & 0xFF) / 255
    let green = CGFloat((hex >> 8) & 0xFF) / 255
    let blue = CGFloat(hex & 0xFF) / 255
    return CGColor(colorSpace: colorSpace, components: [red, green, blue, alpha])!
}

func roundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func linearGradient(_ colors: [CGColor], _ locations: [CGFloat], in rect: CGRect) {
    guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations) else {
        return
    }
    context.saveGState()
    context.addRect(rect)
    context.clip()
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.midX, y: rect.minY),
        end: CGPoint(x: rect.midX, y: rect.maxY),
        options: []
    )
    context.restoreGState()
}

let accent = color(0x8AC7D8)
let accentSoft = color(0x8AC7D8, alpha: 0.55)

// MARK: - Background

let backgroundRect = CGRect(x: 26, y: 26, width: 972, height: 972)
let backgroundPath = roundedRect(backgroundRect, radius: 228)

context.saveGState()
context.addPath(backgroundPath)
context.clip()

linearGradient(
    [color(0x36414F), color(0x1B222B), color(0x10151B)],
    [0, 0.55, 1],
    in: backgroundRect
)

// Soft ambient glow behind the phone.
if let glow = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0x8AC7D8, alpha: 0.18), color(0x8AC7D8, alpha: 0)] as CFArray,
    locations: [0, 1]
) {
    context.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 500, y: 470),
        startRadius: 20,
        endCenter: CGPoint(x: 500, y: 470),
        endRadius: 500,
        options: []
    )
}

// Faint top sheen.
linearGradient(
    [color(0xFFFFFF, alpha: 0.07), color(0xFFFFFF, alpha: 0)],
    [0, 1],
    in: CGRect(x: 26, y: 26, width: 972, height: 420)
)

// Very restrained vertical lines for texture.
context.setStrokeColor(color(0xFFFFFF, alpha: 0.025))
context.setLineWidth(1.5)
for x in stride(from: CGFloat(160), through: CGFloat(864), by: 176) {
    context.move(to: CGPoint(x: x, y: 80))
    context.addLine(to: CGPoint(x: x, y: 944))
}
context.strokePath()

context.restoreGState()

// Subtle rim around the rounded square.
context.addPath(backgroundPath)
context.setStrokeColor(color(0xFFFFFF, alpha: 0.09))
context.setLineWidth(3)
context.strokePath()

// MARK: - Phone silhouette

let phoneRect = CGRect(x: 332, y: 207, width: 360, height: 610)
let phonePath = roundedRect(phoneRect, radius: 78)
let screenRect = phoneRect.insetBy(dx: 17, dy: 17)
let screenPath = roundedRect(screenRect, radius: 62)

// Ghost outlines to the left suggest mirrored copies of the screen.
for (index, offset) in [CGFloat(-78), CGFloat(-39)].enumerated() {
    let ghostRect = phoneRect.offsetBy(dx: offset, dy: 0)
    context.addPath(roundedRect(ghostRect, radius: 78))
    context.setStrokeColor(color(0xC5D4E2, alpha: index == 0 ? 0.10 : 0.18))
    context.setLineWidth(index == 0 ? 4 : 3)
    context.strokePath()
}

// Signal arcs to the right.
let arcCenter = CGPoint(x: phoneRect.maxX, y: phoneRect.midY)
for (index, radius) in [CGFloat(82), CGFloat(140), CGFloat(198)].enumerated() {
    context.saveGState()
    context.setLineCap(.round)
    context.setStrokeColor(color(0x8AC7D8, alpha: [0.95, 0.62, 0.34][index]))
    context.setLineWidth([12, 10, 8][index])
    context.addArc(
        center: arcCenter,
        radius: radius,
        startAngle: -52 * .pi / 180,
        endAngle: 52 * .pi / 180,
        clockwise: false
    )
    context.strokePath()
    context.restoreGState()
}

// Drop shadow under the phone body.
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: 26), blur: 54, color: color(0x000000, alpha: 0.5))
context.addPath(phonePath)
context.setFillColor(color(0x394655))
context.fillPath()
context.restoreGState()

// Metal frame gradient.
context.saveGState()
context.addPath(phonePath)
context.clip()
linearGradient(
    [color(0x53647A), color(0x3A4758), color(0x27313E)],
    [0, 0.5, 1],
    in: phoneRect
)
context.restoreGState()

context.addPath(phonePath)
context.setStrokeColor(color(0xBFD0E0, alpha: 0.32))
context.setLineWidth(2.5)
context.strokePath()

// Screen.
context.saveGState()
context.addPath(screenPath)
context.clip()
linearGradient(
    [color(0x0C1117), color(0x121A23), color(0x1B2530)],
    [0, 0.6, 1],
    in: screenRect
)

// A soft reflection sweeping across the panel.
context.saveGState()
context.translateBy(x: screenRect.minX, y: screenRect.minY)
context.rotate(by: -24 * .pi / 180)
let shine = CGRect(x: -260, y: 90, width: 700, height: 150)
linearGradient(
    [color(0xFFFFFF, alpha: 0), color(0xFFFFFF, alpha: 0.055), color(0xFFFFFF, alpha: 0)],
    [0, 0.5, 1],
    in: shine
)
context.restoreGState()

// Soft top light on the panel.
linearGradient(
    [color(0xFFFFFF, alpha: 0.035), color(0xFFFFFF, alpha: 0)],
    [0, 1],
    in: screenRect
)
context.restoreGState()

context.addPath(screenPath)
context.setStrokeColor(color(0xFFFFFF, alpha: 0.06))
context.setLineWidth(1.5)
context.strokePath()

// Speaker notch.
let notchRect = CGRect(x: phoneRect.midX - 48, y: phoneRect.minY + 25, width: 96, height: 19)
context.addPath(roundedRect(notchRect, radius: 9.5))
context.setFillColor(color(0x111821))
context.fillPath()
context.addPath(roundedRect(notchRect, radius: 9.5))
context.setStrokeColor(color(0xFFFFFF, alpha: 0.05))
context.setLineWidth(1)
context.strokePath()

// Camera dot inside the notch.
context.setFillColor(color(0x33404E))
context.fillEllipse(in: CGRect(x: notchRect.maxX - 20, y: notchRect.midY - 4, width: 8, height: 8))

// Home indicator.
let homeRect = CGRect(x: phoneRect.midX - 52, y: phoneRect.maxY - 36, width: 104, height: 8)
context.addPath(roundedRect(homeRect, radius: 4))
context.setFillColor(color(0xFFFFFF, alpha: 0.28))
context.fillPath()

// MARK: - Export

guard let image = context.makeImage() else {
    fatalError("Unable to render image")
}

let bitmap = NSBitmapImageRep(cgImage: image)
guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode PNG")
}

do {
    try pngData.write(to: URL(fileURLWithPath: outputPath))
    print("Wrote \(outputPath) (\(Int(canvas))x\(Int(canvas)))")
} catch {
    fatalError("Unable to write \(outputPath): \(error)")
}
