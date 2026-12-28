#!/usr/bin/env swift
// Generates @3x (1140x228) Liquid Glass download CTA PNGs for zh-Hans / ja / en READMEs,
// automatically reading CFBundleShortVersionString from Info.plist unless overridden on argv[1].
// Pass `--classic` to render the standard Liquid Glass button without Christmas holiday accents.

import AppKit
import CoreGraphics
import Foundation

struct ButtonSpec {
    let filename: String
    let label: String
    let fontSize: CGFloat
}

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let plistURL = rootURL.appendingPathComponent("Info.plist")

func readInfoPlistVersion() -> String {
    guard let data = try? Data(contentsOf: plistURL),
          let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let ver = dict["CFBundleShortVersionString"] as? String,
          !ver.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        fputs("error: failed to read CFBundleShortVersionString from \(plistURL.path)\n", stderr)
        exit(1)
    }
    return ver.trimmingCharacters(in: .whitespacesAndNewlines)
}

let rawArgs = Array(CommandLine.arguments.dropFirst())
let christmasTheme = !rawArgs.contains("--classic")
let positionalArgs = rawArgs.filter { !$0.hasPrefix("--") }
let version = positionalArgs.first ?? readInfoPlistVersion()
let badgeText = "v\(version) · Universal 2"

let specs: [ButtonSpec] = [
    ButtonSpec(filename: "btn-download.png", label: "下载最新版本", fontSize: 19.0),
    ButtonSpec(filename: "btn-download-ja.png", label: "最新版をダウンロード", fontSize: 15.0),
    ButtonSpec(filename: "btn-download-en.png", label: "Download Latest", fontSize: 17.5),
]

// MARK: - Holiday Vector Drawing Helpers (CoreGraphics bottom-left origin)

func drawSnowflake(in cg: CGContext, center: CGPoint, radius: CGFloat, alpha: CGFloat, lineWidth: CGFloat = 0.95) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, alpha])!)
    cg.setLineWidth(lineWidth)
    cg.setLineCap(.round)
    for i in 0..<6 {
        let angle = CGFloat(i) * (.pi / 3.0) + .pi / 6.0
        let dx = cos(angle)
        let dy = sin(angle)
        cg.move(to: .zero)
        cg.addLine(to: CGPoint(x: dx * radius, y: dy * radius))
        // Delicate side crystal branches at 62% of arm length
        let bDist = radius * 0.62
        let bLen = radius * 0.34
        let bx = dx * bDist
        let by = dy * bDist
        for sign in [-1.0, 1.0] as [CGFloat] {
            let ba = angle + sign * (.pi / 4.0)
            cg.move(to: CGPoint(x: bx, y: by))
            cg.addLine(to: CGPoint(x: bx + cos(ba) * bLen, y: by + sin(ba) * bLen))
        }
    }
    cg.strokePath()
    // Tiny center ice jewel dot
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, min(1.0, alpha * 1.25)])!)
    cg.fillEllipse(in: CGRect(x: -lineWidth * 0.9, y: -lineWidth * 0.9, width: lineWidth * 1.8, height: lineWidth * 1.8))
    cg.restoreGState()
}

func drawSparkleStar(in cg: CGContext, center: CGPoint, radius: CGFloat, color: [CGFloat]) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let inner = radius * 0.24
    let path = CGMutablePath()
    for i in 0..<8 {
        let angle = CGFloat(i) * (.pi / 4.0)
        let r = (i % 2 == 0) ? radius : inner
        let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
    }
    path.closeSubpath()
    cg.saveGState()
    cg.addPath(path)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: color)!)
    cg.fillPath()
    cg.restoreGState()
}

func drawSnowCap(in cg: CGContext, xStart: CGFloat, xEnd: CGFloat, topY: CGFloat, height: CGFloat, dipMid: CGFloat) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let w = xEnd - xStart
    let p = CGMutablePath()
    // Smooth organic snow pillow sitting gently across the top glass edge
    p.move(to: CGPoint(x: xStart, y: topY - 0.8))
    p.addCurve(
        to: CGPoint(x: xStart + w * 0.34, y: topY + height),
        control1: CGPoint(x: xStart + w * 0.07, y: topY + height * 0.85),
        control2: CGPoint(x: xStart + w * 0.20, y: topY + height * 1.06)
    )
    p.addCurve(
        to: CGPoint(x: xStart + w * 0.68, y: topY + height * 0.92),
        control1: CGPoint(x: xStart + w * 0.46, y: topY + height * 0.88),
        control2: CGPoint(x: xStart + w * 0.57, y: topY + height * 1.08)
    )
    p.addCurve(
        to: CGPoint(x: xEnd, y: topY - 0.8),
        control1: CGPoint(x: xStart + w * 0.84, y: topY + height * 0.72),
        control2: CGPoint(x: xStart + w * 0.95, y: topY + height * 0.28)
    )
    // Gentle icy icicle-soft scalloped underside hugging the glass bevel
    p.addCurve(
        to: CGPoint(x: xStart + w * 0.56, y: topY - dipMid),
        control1: CGPoint(x: xStart + w * 0.84, y: topY - dipMid * 1.25),
        control2: CGPoint(x: xStart + w * 0.70, y: topY - dipMid * 0.45)
    )
    p.addCurve(
        to: CGPoint(x: xStart, y: topY - 0.8),
        control1: CGPoint(x: xStart + w * 0.36, y: topY - dipMid * 1.35),
        control2: CGPoint(x: xStart + w * 0.16, y: topY - dipMid * 0.40)
    )
    p.closeSubpath()

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -1.4),
        blur: 2.8,
        color: CGColor(colorSpace: colorSpace, components: [0.02, 0.24, 0.56, 0.28])!
    )
    cg.addPath(p)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.99, 0.995, 1.0, 0.98])!)
    cg.fillPath()
    cg.restoreGState()

    // Subtle cool-ice lower gradient + crisp light-mode rim on the snow pillow
    cg.saveGState()
    cg.addPath(p)
    cg.clip()
    let snowColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.95, 0.98, 1.0, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.85, 0.93, 1.0, 0.95])!,
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: snowColors, locations: [0.0, 0.62, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: (xStart + xEnd) / 2, y: topY + height),
            end: CGPoint(x: (xStart + xEnd) / 2, y: topY - dipMid - 1),
            options: []
        )
    }
    cg.restoreGState()

    cg.saveGState()
    cg.addPath(p)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.68, 0.84, 0.99, 0.58])!)
    cg.setLineWidth(0.65)
    cg.strokePath()
    cg.restoreGState()
}

func drawSantaHat(in cg: CGContext, cornerX: CGFloat, cornerTopY: CGFloat) {
    // Perched jauntily on the top-left rounded corner of the Liquid Glass button.
    // Fits comfortably inside canvas x: [3, 44], y: [49, 75].
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // 1. Crimson curved hat body tilting gracefully to the left
    let hatBody = CGMutablePath()
    hatBody.move(to: CGPoint(x: cornerX + 2.0, y: cornerTopY - 2.5))
    hatBody.addCurve(
        to: CGPoint(x: cornerX + 16.5, y: cornerTopY + 11.2),
        control1: CGPoint(x: cornerX + 3.5, y: cornerTopY + 6.5),
        control2: CGPoint(x: cornerX + 9.5, y: cornerTopY + 12.2)
    )
    hatBody.addCurve(
        to: CGPoint(x: cornerX + 29.5, y: cornerTopY + 0.5),
        control1: CGPoint(x: cornerX + 22.8, y: cornerTopY + 10.2),
        control2: CGPoint(x: cornerX + 27.5, y: cornerTopY + 5.5)
    )
    hatBody.addLine(to: CGPoint(x: cornerX + 2.0, y: cornerTopY - 2.5))
    hatBody.closeSubpath()

    // Drooping tail on far left leading down to the white pom-pom
    let hatTail = CGMutablePath()
    hatTail.move(to: CGPoint(x: cornerX + 14.5, y: cornerTopY + 11.0))
    hatTail.addCurve(
        to: CGPoint(x: cornerX - 5.2, y: cornerTopY - 1.5),
        control1: CGPoint(x: cornerX + 3.5, y: cornerTopY + 11.5),
        control2: CGPoint(x: cornerX - 4.8, y: cornerTopY + 5.8)
    )
    hatTail.addCurve(
        to: CGPoint(x: cornerX + 3.8, y: cornerTopY - 0.8),
        control1: CGPoint(x: cornerX - 2.5, y: cornerTopY - 3.6),
        control2: CGPoint(x: cornerX + 1.2, y: cornerTopY - 2.5)
    )
    hatTail.addCurve(
        to: CGPoint(x: cornerX + 14.5, y: cornerTopY + 11.0),
        control1: CGPoint(x: cornerX + 5.2, y: cornerTopY + 4.8),
        control2: CGPoint(x: cornerX + 9.2, y: cornerTopY + 8.6)
    )
    hatTail.closeSubpath()

    // Soft shadow for hat volume
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0.5, height: -2.0),
        blur: 3.5,
        color: CGColor(colorSpace: colorSpace, components: [0.06, 0.08, 0.18, 0.34])!
    )
    cg.addPath(hatTail)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.78, 0.09, 0.18, 1.0])!)
    cg.fillPath()
    cg.addPath(hatBody)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.90, 0.13, 0.23, 1.0])!)
    cg.fillPath()
    cg.restoreGState()

    // Rich crimson gradient on hat tail (slightly deeper fold tone)
    cg.saveGState()
    cg.addPath(hatTail)
    cg.clip()
    let tailColors = [
        CGColor(colorSpace: colorSpace, components: [0.92, 0.16, 0.26, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.68, 0.06, 0.14, 1.0])!,
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: tailColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            g,
            start: CGPoint(x: cornerX + 12, y: cornerTopY + 11),
            end: CGPoint(x: cornerX - 5, y: cornerTopY - 2),
            options: []
        )
    }
    cg.restoreGState()

    // Rich Apple-glossy ruby crimson gradient on main hat dome
    cg.saveGState()
    cg.addPath(hatBody)
    cg.clip()
    let domeColors = [
        CGColor(colorSpace: colorSpace, components: [0.98, 0.25, 0.33, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.87, 0.10, 0.20, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.67, 0.05, 0.13, 1.0])!,
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: domeColors, locations: [0.0, 0.52, 1.0]) {
        cg.drawLinearGradient(
            g,
            start: CGPoint(x: cornerX + 15, y: cornerTopY + 11.5),
            end: CGPoint(x: cornerX + 22, y: cornerTopY - 2.0),
            options: []
        )
    }
    // Soft specular highlight along upper curve of hat
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.85, 0.88, 0.36])!)
    cg.setLineWidth(1.6)
    cg.setLineCap(.round)
    cg.move(to: CGPoint(x: cornerX + 11.0, y: cornerTopY + 8.6))
    cg.addQuadCurve(to: CGPoint(x: cornerX + 23.0, y: cornerTopY + 5.8), control: CGPoint(x: cornerX + 17.5, y: cornerTopY + 9.8))
    cg.strokePath()
    cg.restoreGState()

    // 2. Fluffy white fur cuff hugging the rounded top-left button corner
    let cuffPuffs: [(CGFloat, CGFloat, CGFloat)] = [
        (cornerX + 1.5, cornerTopY - 4.4, 3.6),
        (cornerX + 6.2, cornerTopY - 2.4, 3.9),
        (cornerX + 11.4, cornerTopY - 0.9, 4.0),
        (cornerX + 16.8, cornerTopY + 0.2, 4.0),
        (cornerX + 22.4, cornerTopY + 0.7, 3.9),
        (cornerX + 27.6, cornerTopY + 0.6, 3.6),
        (cornerX + 31.6, cornerTopY - 0.1, 3.0),
    ]
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -1.4),
        blur: 2.8,
        color: CGColor(colorSpace: colorSpace, components: [0.04, 0.18, 0.44, 0.30])!
    )
    let cuffPath = CGMutablePath()
    for (cx, cy, r) in cuffPuffs {
        cuffPath.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    }
    cg.addPath(cuffPath)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.99, 0.995, 1.0, 1.0])!)
    cg.fillPath()
    cg.restoreGState()

    // Soft cool shading on bottom edge of fur cuff for plush volume
    cg.saveGState()
    cg.addPath(cuffPath)
    cg.clip()
    let furColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.95, 0.97, 1.0, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.84, 0.89, 0.96, 1.0])!,
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: furColors, locations: [0.0, 0.58, 1.0]) {
        cg.drawLinearGradient(
            g,
            start: CGPoint(x: cornerX + 16, y: cornerTopY + 5.0),
            end: CGPoint(x: cornerX + 16, y: cornerTopY - 8.5),
            options: []
        )
    }
    cg.restoreGState()

    // 3. Cute fluffy pom-pom at the dangling left tip
    let pomCenter = CGPoint(x: cornerX - 5.2, y: cornerTopY - 3.6)
    let pomR: CGFloat = 3.9
    let pomRect = CGRect(x: pomCenter.x - pomR, y: pomCenter.y - pomR, width: pomR * 2, height: pomR * 2)
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -1.4),
        blur: 2.6,
        color: CGColor(colorSpace: colorSpace, components: [0.05, 0.14, 0.34, 0.30])!
    )
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!)
    cg.fillEllipse(in: pomRect)
    cg.restoreGState()

    cg.saveGState()
    cg.addEllipse(in: pomRect)
    cg.clip()
    let pomColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.85, 0.90, 0.97, 1.0])!,
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: pomColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            g,
            startCenter: CGPoint(x: pomCenter.x - 1.2, y: pomCenter.y + 1.3),
            startRadius: 0.4,
            endCenter: pomCenter,
            endRadius: pomR * 1.15,
            options: [.drawsAfterEndLocation]
        )
    }
    cg.restoreGState()
}

func drawHollyLeaf(in cg: CGContext, origin: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    cg.saveGState()
    cg.translateBy(x: origin.x, y: origin.y)
    cg.rotate(by: angle)

    // Scalloped holly leaf silhouette extending from (0,0) to (length,0)
    let leaf = CGMutablePath()
    leaf.move(to: .zero)
    leaf.addQuadCurve(to: CGPoint(x: length * 0.38, y: width * 0.92), control: CGPoint(x: length * 0.16, y: width * 0.25))
    leaf.addQuadCurve(to: CGPoint(x: length * 0.72, y: width * 0.72), control: CGPoint(x: length * 0.56, y: width * 0.36))
    leaf.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.88, y: width * 0.22))
    leaf.addQuadCurve(to: CGPoint(x: length * 0.72, y: -width * 0.72), control: CGPoint(x: length * 0.88, y: -width * 0.22))
    leaf.addQuadCurve(to: CGPoint(x: length * 0.38, y: -width * 0.92), control: CGPoint(x: length * 0.56, y: -width * 0.36))
    leaf.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.16, y: -width * 0.25))
    leaf.closeSubpath()

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -1.4),
        blur: 2.6,
        color: CGColor(colorSpace: colorSpace, components: [0.02, 0.16, 0.22, 0.34])!
    )
    cg.addPath(leaf)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.55, 0.28, 1.0])!)
    cg.fillPath()
    cg.restoreGState()

    cg.saveGState()
    cg.addPath(leaf)
    cg.clip()
    let leafColors = [
        CGColor(colorSpace: colorSpace, components: [0.22, 0.76, 0.42, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.08, 0.54, 0.27, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.04, 0.38, 0.18, 1.0])!,
    ] as CFArray
    if let g = CGGradient(colorsSpace: colorSpace, colors: leafColors, locations: [0.0, 0.55, 1.0]) {
        cg.drawLinearGradient(
            g,
            start: CGPoint(x: length * 0.4, y: width),
            end: CGPoint(x: length * 0.6, y: -width),
            options: []
        )
    }
    // Delicate center vein highlight
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.76, 0.98, 0.84, 0.48])!)
    cg.setLineWidth(0.75)
    cg.setLineCap(.round)
    cg.move(to: CGPoint(x: length * 0.10, y: 0))
    cg.addLine(to: CGPoint(x: length * 0.86, y: 0))
    cg.strokePath()
    cg.restoreGState()

    cg.restoreGState()
}

func drawHollyAccent(in cg: CGContext, anchor: CGPoint) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    // Two emerald holly leaves gracefully fanning along the top-right curve
    drawHollyLeaf(in: cg, origin: anchor, angle: 2.74, length: 16.5, width: 5.4)  // upper-left sweep
    drawHollyLeaf(in: cg, origin: anchor, angle: -0.78, length: 15.5, width: 5.0) // lower-right sweep

    // Three glossy ruby berries clustered at the leaf junction
    let berries: [(CGFloat, CGFloat, CGFloat)] = [
        (anchor.x - 2.6, anchor.y - 1.2, 2.75),
        (anchor.x + 2.4, anchor.y - 1.7, 2.65),
        (anchor.x - 0.1, anchor.y + 1.9, 2.85),
    ]
    for (bx, by, br) in berries {
        let rect = CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2)
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -1.0),
            blur: 2.0,
            color: CGColor(colorSpace: colorSpace, components: [0.22, 0.02, 0.05, 0.42])!
        )
        cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.88, 0.12, 0.20, 1.0])!)
        cg.fillEllipse(in: rect)
        cg.restoreGState()

        cg.saveGState()
        cg.addEllipse(in: rect)
        cg.clip()
        let bColors = [
            CGColor(colorSpace: colorSpace, components: [1.0, 0.34, 0.38, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [0.86, 0.10, 0.18, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [0.58, 0.03, 0.09, 1.0])!,
        ] as CFArray
        if let g = CGGradient(colorsSpace: colorSpace, colors: bColors, locations: [0.0, 0.55, 1.0]) {
            cg.drawRadialGradient(
                g,
                startCenter: CGPoint(x: bx - br * 0.32, y: by + br * 0.35),
                startRadius: 0.2,
                endCenter: CGPoint(x: bx, y: by),
                endRadius: br * 1.15,
                options: [.drawsAfterEndLocation]
            )
        }
        cg.restoreGState()

        // Crisp specular pearl highlight dot
        cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.94, 0.94, 0.88])!)
        cg.fillEllipse(in: CGRect(x: bx - br * 0.48, y: by + br * 0.12, width: br * 0.58, height: br * 0.58))
    }
}

// MARK: - Main Button Renderer

func renderButton(spec: ButtonSpec, badgeText: String, outURL: URL) throws {
    let ptW: CGFloat = 380
    let ptH: CGFloat = 76
    let scale: CGFloat = 3
    let pxW = Int(ptW * scale)
    let pxH = Int(ptH * scale)

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "MakeDownloadBtn", code: 1)
    }
    rep.size = NSSize(width: ptW, height: ptH)

    NSGraphicsContext.saveGraphicsState()
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "MakeDownloadBtn", code: 2)
    }
    NSGraphicsContext.current = nsCtx
    let cg = nsCtx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.setShouldSmoothFonts(true)
    cg.interpolationQuality = .high

    // Clear transparent canvas
    cg.clear(CGRect(x: 0, y: 0, width: ptW, height: ptH))

    // Shift button slightly lower by 2pt in holiday mode to give generous 14pt top headroom for the Santa hat & snow caps
    let btnRect = CGRect(x: 12, y: christmasTheme ? 10 : 12, width: 356, height: 52)
    let cornerRadius: CGFloat = 17
    let btnPath = CGPath(roundedRect: btnRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // 1. Soft blue ambient drop shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: christmasTheme ? -3.8 : -4.5),
        blur: christmasTheme ? 9.0 : 10.5,
        color: CGColor(colorSpace: colorSpace, components: [0.0, 0.46, 1.0, 0.34])!
    )
    cg.addPath(btnPath)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.07, 0.56, 1.0, 1.0])!)
    cg.fillPath()
    cg.restoreGState()

    // 2. Main glossy Liquid Glass blue vertical gradient
    cg.saveGState()
    cg.addPath(btnPath)
    cg.clip()
    let bgColors = [
        CGColor(colorSpace: colorSpace, components: [0.44, 0.77, 1.00, 1.0])!, // top bright winter sky
        CGColor(colorSpace: colorSpace, components: [0.16, 0.63, 1.00, 1.0])!, // upper-mid
        CGColor(colorSpace: colorSpace, components: [0.06, 0.55, 1.00, 1.0])!, // center
        CGColor(colorSpace: colorSpace, components: [0.02, 0.48, 0.98, 1.0])!, // bottom rich sapphire
    ] as CFArray
    let bgLocations: [CGFloat] = [0.0, 0.28, 0.62, 1.0]
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: bgLocations) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: btnRect.midX, y: btnRect.maxY),
            end: CGPoint(x: btnRect.midX, y: btnRect.minY),
            options: []
        )
    }

    // Subtle upper liquid sheen arc
    cg.saveGState()
    let sheenRect = CGRect(x: btnRect.minX + 6, y: btnRect.midY + 2, width: btnRect.width - 12, height: btnRect.height * 0.52)
    let sheenPath = CGPath(roundedRect: sheenRect, cornerWidth: 14, cornerHeight: 14, transform: nil)
    cg.addPath(sheenPath)
    cg.clip()
    let sheenColors = [
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.22])!,
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.0])!,
    ] as CFArray
    if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            sheenGrad,
            start: CGPoint(x: btnRect.midX, y: btnRect.maxY),
            end: CGPoint(x: btnRect.midX, y: btnRect.midY + 2),
            options: []
        )
    }
    cg.restoreGState()

    // Holiday inside-glass winter snowflakes & warm gold/frost micro-sparkles (near edges, clear of text!)
    if christmasTheme {
        drawSnowflake(in: cg, center: CGPoint(x: btnRect.minX + 13.5, y: btnRect.minY + 11.5), radius: 5.8, alpha: 0.21, lineWidth: 0.85)
        drawSnowflake(in: cg, center: CGPoint(x: btnRect.maxX - 13.5, y: btnRect.minY + 11.5), radius: 6.0, alpha: 0.20, lineWidth: 0.85)
        drawSnowflake(in: cg, center: CGPoint(x: btnRect.minX + 46, y: btnRect.maxY - 9), radius: 4.4, alpha: 0.19, lineWidth: 0.72)
        drawSnowflake(in: cg, center: CGPoint(x: btnRect.maxX - 48, y: btnRect.maxY - 9.5), radius: 4.6, alpha: 0.19, lineWidth: 0.72)

        // Subtle warm-gold & snow-white 4-point holiday glints
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.minX + 34, y: btnRect.minY + 10), radius: 3.2, color: [1.0, 0.95, 0.72, 0.62])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.maxX - 36, y: btnRect.minY + 11), radius: 3.0, color: [1.0, 0.95, 0.72, 0.58])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.midX + 6, y: btnRect.maxY - 7.5), radius: 2.8, color: [1.0, 1.0, 1.0, 0.55])

        // Gentle falling snow bokeh dots
        let snowDots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (btnRect.minX + 24, btnRect.maxY - 17, 1.4, 0.34),
            (btnRect.minX + 82, btnRect.minY + 8, 1.2, 0.24),
            (btnRect.midX - 14, btnRect.minY + 7, 1.3, 0.22),
            (btnRect.maxX - 66, btnRect.minY + 8, 1.2, 0.26),
            (btnRect.maxX - 12, btnRect.midY + 6, 1.5, 0.32),
        ]
        for (dx, dy, dr, da) in snowDots {
            cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, da])!)
            cg.fillEllipse(in: CGRect(x: dx - dr, y: dy - dr, width: dr * 2, height: dr * 2))
        }
    }
    cg.restoreGState()

    // 3. Outer crisp blue border + inner Liquid Glass specular rim
    cg.saveGState()
    cg.addPath(btnPath)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.02, 0.43, 0.92, 1.0])!)
    cg.setLineWidth(1.2)
    cg.strokePath()

    let innerRect = btnRect.insetBy(dx: 1.5, dy: 1.5)
    let innerPath = CGPath(roundedRect: innerRect, cornerWidth: cornerRadius - 1.5, cornerHeight: cornerRadius - 1.5, transform: nil)
    cg.addPath(innerPath)
    cg.setLineWidth(1.1)
    cg.replacePathWithStrokedPath()
    cg.clip()
    let rimColors = [
        CGColor(colorSpace: colorSpace, components: [0.88, 0.96, 1.0, 0.85])!,
        CGColor(colorSpace: colorSpace, components: [0.70, 0.88, 1.0, 0.45])!,
        CGColor(colorSpace: colorSpace, components: [0.82, 0.93, 1.0, 0.72])!,
    ] as CFArray
    if let rimGrad = CGGradient(colorsSpace: colorSpace, colors: rimColors, locations: [0.0, 0.5, 1.0]) {
        cg.drawLinearGradient(
            rimGrad,
            start: CGPoint(x: innerRect.midX, y: innerRect.maxY),
            end: CGPoint(x: innerRect.midX, y: innerRect.minY),
            options: []
        )
    }
    cg.restoreGState()

    // 4. Measure icon + main label + version pill badge for perfect horizontal & vertical centering
    let labelFont = NSFont.systemFont(ofSize: spec.fontSize, weight: .semibold)
    let labelShadow = NSShadow()
    labelShadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.14)
    labelShadow.shadowOffset = NSSize(width: 0, height: -0.7)
    labelShadow.shadowBlurRadius = 1.5
    let labelAttrs: [NSAttributedString.Key: Any] = [
        .font: labelFont,
        .foregroundColor: NSColor.white,
        .shadow: labelShadow,
    ]
    let labelStr = NSAttributedString(string: spec.label, attributes: labelAttrs)
    let labelSize = labelStr.size()

    let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .semibold)
    let badgeAttrs: [NSAttributedString.Key: Any] = [
        .font: badgeFont,
        .foregroundColor: NSColor.white,
    ]
    let badgeStr = NSAttributedString(string: badgeText, attributes: badgeAttrs)
    let badgeTextSize = badgeStr.size()
    let badgePadX: CGFloat = 11.5
    let badgeW = ceil(badgeTextSize.width) + badgePadX * 2
    let badgeH: CGFloat = 25.0

    let iconSize: CGFloat = 17.5
    let gapIconLabel: CGFloat = 9.0
    let gapLabelBadge: CGFloat = 11.5
    let totalW = iconSize + gapIconLabel + ceil(labelSize.width) + gapLabelBadge + badgeW
    let startX = round(btnRect.midX - totalW / 2.0)

    // 5. Crisp vector download icon (arrow + tray bar)
    let iconCenterX = startX + iconSize / 2.0
    let iconCenterY = btnRect.midY
    cg.saveGState()
    cg.setStrokeColor(NSColor.white.cgColor)
    cg.setLineWidth(2.05)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.move(to: CGPoint(x: iconCenterX, y: iconCenterY + 8.0))
    cg.addLine(to: CGPoint(x: iconCenterX, y: iconCenterY - 3.5))
    cg.move(to: CGPoint(x: iconCenterX - 5.2, y: iconCenterY + 1.2))
    cg.addLine(to: CGPoint(x: iconCenterX, y: iconCenterY - 4.0))
    cg.addLine(to: CGPoint(x: iconCenterX + 5.2, y: iconCenterY + 1.2))
    cg.move(to: CGPoint(x: iconCenterX - 6.2, y: iconCenterY - 8.2))
    cg.addLine(to: CGPoint(x: iconCenterX + 6.2, y: iconCenterY - 8.2))
    cg.strokePath()
    cg.restoreGState()

    // 6. Main label
    let labelX = startX + iconSize + gapIconLabel
    let labelY = btnRect.midY - labelSize.height / 2.0 + 0.5
    labelStr.draw(at: NSPoint(x: labelX, y: labelY))

    // 7. Translucent glass version pill badge
    let badgeX = labelX + ceil(labelSize.width) + gapLabelBadge
    let badgeY = btnRect.midY - badgeH / 2.0
    let badgeRect = CGRect(x: badgeX, y: badgeY, width: badgeW, height: badgeH)
    let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: badgeH / 2.0, cornerHeight: badgeH / 2.0, transform: nil)
    cg.saveGState()
    cg.addPath(badgePath)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.15])!)
    cg.fillPath()
    cg.addPath(badgePath)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.56])!)
    cg.setLineWidth(1.0)
    cg.strokePath()
    cg.restoreGState()

    let badgeTextX = badgeRect.midX - badgeTextSize.width / 2.0
    let badgeTextY = badgeRect.midY - badgeTextSize.height / 2.0 + 0.5
    badgeStr.draw(at: NSPoint(x: badgeTextX, y: badgeTextY))

    // 8. Christmas holiday exterior ornaments resting on top rim (zero overlap with text/badge!)
    if christmasTheme {
        // Two gentle frosty snow pillows resting on the top rim
        drawSnowCap(in: cg, xStart: 78, xEnd: 158, topY: btnRect.maxY - 0.5, height: 4.2, dipMid: 2.3)
        drawSnowCap(in: cg, xStart: 238, xEnd: 312, topY: btnRect.maxY - 0.5, height: 3.9, dipMid: 2.1)

        // Jaunty Santa hat perched on top-left corner
        drawSantaHat(in: cg, cornerX: btnRect.minX + 1.5, cornerTopY: btnRect.maxY - 0.5)

        // Emerald holly leaves + three glossy ruby berries on top-right corner
        drawHollyAccent(in: cg, anchor: CGPoint(x: btnRect.maxX - 9.0, y: btnRect.maxY - 2.0))

        // Tiny crisp golden star twinkle floating gently beside the holly & Santa hat
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.minX + 49, y: btnRect.maxY + 7.2), radius: 3.5, color: [0.98, 0.78, 0.24, 0.92])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.maxX - 38, y: btnRect.maxY + 7.6), radius: 3.1, color: [0.98, 0.78, 0.24, 0.88])
    }

    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "MakeDownloadBtn", code: 3)
    }
    try pngData.write(to: outURL)
}

let assetsDir = rootURL.appendingPathComponent("assets")
for spec in specs {
    let outURL = assetsDir.appendingPathComponent(spec.filename)
    try renderButton(spec: spec, badgeText: badgeText, outURL: outURL)
    print("Generated: \(outURL.path) (\(badgeText)\(christmasTheme ? " · Christmas" : ""))")
}
