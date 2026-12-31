#!/usr/bin/env swift
// Generates @3x (1140x228) Liquid Glass download CTA PNGs for zh-Hans / ja / en READMEs,
// automatically reading CFBundleShortVersionString from Info.plist unless overridden on argv[1].
// Pass `--classic` to render the classic sapphire Liquid Glass button without 2027 New Year theme.

import AppKit
import CoreGraphics
import Foundation

struct ButtonSpec {
    let filename: String
    let label: String
    let fontSize: CGFloat
    let newYearBadgeSuffix: String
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
let newYearTheme = !rawArgs.contains("--classic")
let positionalArgs = rawArgs.filter { !$0.hasPrefix("--") }
let version = positionalArgs.first ?? readInfoPlistVersion()

let specs: [ButtonSpec] = [
    ButtonSpec(filename: "btn-download.png", label: "下载最新版本", fontSize: 19.0, newYearBadgeSuffix: "2027 新年"),
    ButtonSpec(filename: "btn-download-ja.png", label: "最新版をダウンロード", fontSize: 15.0, newYearBadgeSuffix: "2027 新年"),
    ButtonSpec(filename: "btn-download-en.png", label: "Download Latest", fontSize: 17.5, newYearBadgeSuffix: "2027"),
]

// MARK: - 2027 New Year Vector Drawing Helpers (CoreGraphics bottom-left origin)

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

func drawGlassFirework(in cg: CGContext, center: CGPoint, radius: CGFloat, alpha: CGFloat) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.setLineCap(.round)
    let rayCount = 8
    for i in 0..<rayCount {
        let angle = CGFloat(i) * (.pi * 2.0 / CGFloat(rayCount))
        let isPrimary = (i % 2 == 0)
        let r0 = radius * 0.26
        let r1 = radius * (isPrimary ? 1.0 : 0.74)
        let dx = cos(angle)
        let dy = sin(angle)
        let strokeComps: [CGFloat] = isPrimary ? [1.0, 0.96, 0.84, alpha] : [1.0, 0.92, 0.94, alpha * 0.82]
        cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: strokeComps)!)
        cg.setLineWidth(isPrimary ? 0.9 : 0.75)
        cg.move(to: CGPoint(x: dx * r0, y: dy * r0))
        cg.addLine(to: CGPoint(x: dx * r1, y: dy * r1))
        cg.strokePath()

        let dotR: CGFloat = isPrimary ? 0.95 : 0.72
        let tipX = dx * (r1 + dotR + 0.8)
        let tipY = dy * (r1 + dotR + 0.8)
        cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.95, 0.80, min(1.0, alpha * 1.15)])!)
        cg.fillEllipse(in: CGRect(x: tipX - dotR, y: tipY - dotR, width: dotR * 2, height: dotR * 2))
    }
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.97, 0.88, min(1.0, alpha * 1.2)])!)
    cg.fillEllipse(in: CGRect(x: -1.0, y: -1.0, width: 2.0, height: 2.0))
    cg.restoreGState()
}

func drawGoldRimArch(in cg: CGContext, xStart: CGFloat, xEnd: CGFloat, topY: CGFloat, archHeight: CGFloat) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let midX = (xStart + xEnd) / 2.0
    let arch = CGMutablePath()
    arch.move(to: CGPoint(x: xStart, y: topY - 0.3))
    arch.addQuadCurve(to: CGPoint(x: xEnd, y: topY - 0.3), control: CGPoint(x: midX, y: topY + archHeight * 1.85))
    arch.addQuadCurve(to: CGPoint(x: xStart, y: topY - 0.3), control: CGPoint(x: midX, y: topY + archHeight * 0.42))
    arch.closeSubpath()

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -0.8),
        blur: 2.2,
        color: CGColor(colorSpace: colorSpace, components: [0.85, 0.55, 0.06, 0.34])!
    )
    cg.addPath(arch)
    cg.clip()
    let goldColors = [
        CGColor(colorSpace: colorSpace, components: [0.92, 0.64, 0.10, 0.25])!,
        CGColor(colorSpace: colorSpace, components: [1.00, 0.93, 0.62, 0.98])!,
        CGColor(colorSpace: colorSpace, components: [0.98, 0.78, 0.22, 0.96])!,
        CGColor(colorSpace: colorSpace, components: [0.92, 0.64, 0.10, 0.25])!,
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: goldColors, locations: [0.0, 0.38, 0.68, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: xStart, y: topY),
            end: CGPoint(x: xEnd, y: topY),
            options: []
        )
    }
    cg.restoreGState()
}

func drawNewYearLantern(in cg: CGContext, center: CGPoint) {
    // Sculptural 3D glossy red-and-gold Chinese New Year lantern perched on the top-left corner,
    // with silky golden-crimson tassel hanging gracefully down along the left border.
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)

    // 1. Hanging gold ring at top
    cg.saveGState()
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.95, 0.72, 0.16, 1.0])!)
    cg.setLineWidth(1.3)
    cg.strokeEllipse(in: CGRect(x: -2.1, y: 10.6, width: 4.2, height: 4.2))
    cg.restoreGState()

    // 2. Silky golden-red tassel hanging cleanly below bottom cap
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0.3, height: -1.2),
        blur: 2.2,
        color: CGColor(colorSpace: colorSpace, components: [0.28, 0.03, 0.08, 0.34])!
    )
    // Tapered silky golden tassel body
    let tassel = CGMutablePath()
    tassel.move(to: CGPoint(x: -1.1, y: -11.5))
    tassel.addLine(to: CGPoint(x: 1.1, y: -11.5))
    tassel.addLine(to: CGPoint(x: 2.3, y: -23.8))
    tassel.addQuadCurve(to: CGPoint(x: -2.3, y: -23.8), control: CGPoint(x: 0.0, y: -25.0))
    tassel.closeSubpath()
    cg.addPath(tassel)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.96, 0.73, 0.18, 1.0])!)
    cg.fillPath()
    cg.restoreGState()

    cg.saveGState()
    cg.addPath(tassel)
    cg.clip()
    let tasselColors = [
        CGColor(colorSpace: colorSpace, components: [1.00, 0.89, 0.44, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.94, 0.65, 0.12, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.88, 0.24, 0.26, 1.0])!,
    ] as CFArray
    if let tg = CGGradient(colorsSpace: colorSpace, colors: tasselColors, locations: [0.0, 0.52, 1.0]) {
        cg.drawLinearGradient(
            tg,
            start: CGPoint(x: 0, y: -11.5),
            end: CGPoint(x: 0, y: -24.8),
            options: []
        )
    }
    // Delicate tassel thread creases
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.72, 0.36, 0.05, 0.36])!)
    cg.setLineWidth(0.55)
    cg.move(to: CGPoint(x: -0.45, y: -12.8))
    cg.addLine(to: CGPoint(x: -0.95, y: -24.0))
    cg.move(to: CGPoint(x: 0.45, y: -12.8))
    cg.addLine(to: CGPoint(x: 0.95, y: -24.0))
    cg.strokePath()
    cg.restoreGState()

    // Tiny crimson-gold knot bead under bottom collar
    let knotRect = CGRect(x: -1.65, y: -13.3, width: 3.3, height: 3.1)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.98, 0.80, 0.24, 1.0])!)
    cg.fillEllipse(in: knotRect)

    // 3. Plump 3D glossy crimson lantern globe
    let globeRect = CGRect(x: -9.8, y: -8.6, width: 19.6, height: 17.6)
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0.4, height: -2.0),
        blur: 3.4,
        color: CGColor(colorSpace: colorSpace, components: [0.30, 0.02, 0.08, 0.38])!
    )
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [0.88, 0.11, 0.24, 1.0])!)
    cg.fillEllipse(in: globeRect)
    cg.restoreGState()

    cg.saveGState()
    cg.addEllipse(in: globeRect)
    cg.clip()
    // Warm sunlit inner glow radial gradient for tactile 3D silk volume
    let globeColors = [
        CGColor(colorSpace: colorSpace, components: [1.00, 0.54, 0.46, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.94, 0.17, 0.31, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.76, 0.05, 0.18, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.56, 0.02, 0.12, 1.0])!,
    ] as CFArray
    if let gg = CGGradient(colorsSpace: colorSpace, colors: globeColors, locations: [0.0, 0.38, 0.78, 1.0]) {
        cg.drawRadialGradient(
            gg,
            startCenter: CGPoint(x: -2.2, y: 2.6),
            startRadius: 0.8,
            endCenter: CGPoint(x: 0.5, y: -0.2),
            endRadius: 11.4,
            options: [.drawsAfterEndLocation]
        )
    }

    // Subtle metallic champagne-gold curved lantern meridian ribs
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.00, 0.88, 0.48, 0.62])!)
    cg.setLineWidth(0.85)
    for sign in [-1.0, 1.0] as [CGFloat] {
        cg.move(to: CGPoint(x: sign * 3.1, y: 8.6))
        cg.addQuadCurve(to: CGPoint(x: sign * 3.1, y: -8.2), control: CGPoint(x: sign * 6.4, y: 0.2))
        cg.strokePath()
    }
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.00, 0.90, 0.56, 0.38])!)
    cg.setLineWidth(0.7)
    cg.move(to: CGPoint(x: 0, y: 8.6))
    cg.addLine(to: CGPoint(x: 0, y: -8.2))
    cg.strokePath()

    // Glossy specular glass reflection crescent on upper-left
    cg.saveGState()
    cg.translateBy(x: -4.1, y: 3.4)
    cg.rotate(by: -0.35)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.96, 0.94, 0.30])!)
    cg.fillEllipse(in: CGRect(x: -2.0, y: -3.2, width: 4.0, height: 6.4))
    cg.restoreGState()
    cg.restoreGState()

    // 4. Sculpted metallic gold top & bottom caps
    let capSpecs: [(CGRect, CGFloat)] = [
        (CGRect(x: -4.4, y: 7.9, width: 8.8, height: 2.9), 1.3),
        (CGRect(x: -4.0, y: -10.5, width: 8.0, height: 2.7), 1.2),
    ]
    let capColors = [
        CGColor(colorSpace: colorSpace, components: [0.80, 0.52, 0.08, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [1.00, 0.92, 0.56, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.96, 0.74, 0.18, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.74, 0.46, 0.06, 1.0])!,
    ] as CFArray
    for (rect, r) in capSpecs {
        let capPath = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        cg.saveGState()
        cg.addPath(capPath)
        cg.clip()
        if let cgGrad = CGGradient(colorsSpace: colorSpace, colors: capColors, locations: [0.0, 0.35, 0.68, 1.0]) {
            cg.drawLinearGradient(
                cgGrad,
                start: CGPoint(x: rect.minX, y: rect.midY),
                end: CGPoint(x: rect.maxX, y: rect.midY),
                options: []
            )
        }
        cg.restoreGState()
    }

    cg.restoreGState()
}

func drawDelicateFireworkAccent(in cg: CGContext, center: CGPoint) {
    // Airy, luminous champagne-gold & coral-rose New Year firework burst on the top-right corner.
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)

    // 1. Soft radiant champagne-gold glow halo behind burst
    let haloColors = [
        CGColor(colorSpace: colorSpace, components: [1.00, 0.96, 0.76, 0.85])!,
        CGColor(colorSpace: colorSpace, components: [0.99, 0.80, 0.28, 0.38])!,
        CGColor(colorSpace: colorSpace, components: [0.98, 0.62, 0.22, 0.0])!,
    ] as CFArray
    if let haloGrad = CGGradient(colorsSpace: colorSpace, colors: haloColors, locations: [0.0, 0.42, 1.0]) {
        cg.drawRadialGradient(
            haloGrad,
            startCenter: .zero,
            startRadius: 0.3,
            endCenter: .zero,
            endRadius: 9.2,
            options: []
        )
    }

    // 2. Crisp slender radiating gold, ivory & rose firework trails
    cg.setLineCap(.round)
    let rays: [(CGFloat, CGFloat, CGFloat, Int)] = [
        // (angleRad, innerR, outerR, kind: 0=gold, 1=crimson, 2=ivory)
        (0.18, 2.2, 10.6, 0),
        (0.68, 2.4, 8.2, 1),
        (1.18, 2.2, 11.2, 0),
        (1.70, 2.4, 8.4, 2),
        (2.22, 2.2, 10.8, 0),
        (2.74, 2.4, 8.0, 1),
        (3.26, 2.2, 10.0, 0),
        (3.78, 2.4, 7.6, 2),
        (4.30, 2.2, 9.4, 0),
        (4.82, 2.4, 7.8, 1),
        (5.34, 2.2, 10.2, 0),
        (5.86, 2.4, 8.0, 2),
    ]

    for (angle, r0, r1, kind) in rays {
        let dx = cos(angle)
        let dy = sin(angle)
        let strokeComps: [CGFloat]
        let dotComps: [CGFloat]
        let lw: CGFloat
        if kind == 0 {
            strokeComps = [0.96, 0.75, 0.18, 0.96]
            dotComps = [1.00, 0.87, 0.34, 1.0]
            lw = 1.25
        } else if kind == 1 {
            strokeComps = [0.95, 0.28, 0.42, 0.92]
            dotComps = [0.98, 0.36, 0.50, 0.96]
            lw = 1.05
        } else {
            strokeComps = [1.00, 0.95, 0.78, 0.90]
            dotComps = [1.00, 0.98, 0.88, 0.96]
            lw = 0.95
        }
        cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: strokeComps)!)
        cg.setLineWidth(lw)
        cg.move(to: CGPoint(x: dx * r0, y: dy * r0))
        cg.addLine(to: CGPoint(x: dx * r1, y: dy * r1))
        cg.strokePath()

        let dotR: CGFloat = (kind == 0) ? 1.15 : 0.92
        let td = r1 + dotR + 0.95
        cg.setFillColor(CGColor(colorSpace: colorSpace, components: dotComps)!)
        cg.fillEllipse(in: CGRect(x: dx * td - dotR, y: dy * td - dotR, width: dotR * 2, height: dotR * 2))
    }

    // 3. Luminous golden-white 4-point star center core
    drawSparkleStar(in: cg, center: .zero, radius: 4.2, color: [1.0, 0.98, 0.86, 0.98])
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 0.96, 1.0])!)
    cg.fillEllipse(in: CGRect(x: -1.45, y: -1.45, width: 2.9, height: 2.9))
    cg.restoreGState()
}

// MARK: - Main Button Renderer

func renderButton(spec: ButtonSpec, outURL: URL) throws {
    let badgeText = newYearTheme ? "v\(version) · \(spec.newYearBadgeSuffix)" : "v\(version) · Universal 2"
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

    // Shift button slightly lower by 2pt in holiday mode to give generous 14pt top headroom for the lantern & firework
    let btnRect = CGRect(x: 12, y: newYearTheme ? 10 : 12, width: 356, height: 52)
    let cornerRadius: CGFloat = 17
    let btnPath = CGPath(roundedRect: btnRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // 1. Soft glowing ambient drop shadow (Festive Crimson in New Year mode, Sapphire Blue in classic mode)
    cg.saveGState()
    let shadowComps: [CGFloat] = newYearTheme ? [0.88, 0.10, 0.27, 0.36] : [0.0, 0.46, 1.0, 0.34]
    let baseFillComps: [CGFloat] = newYearTheme ? [0.88, 0.11, 0.25, 1.0] : [0.07, 0.56, 1.0, 1.0]
    cg.setShadow(
        offset: CGSize(width: 0, height: newYearTheme ? -3.8 : -4.5),
        blur: newYearTheme ? 9.5 : 10.5,
        color: CGColor(colorSpace: colorSpace, components: shadowComps)!
    )
    cg.addPath(btnPath)
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: baseFillComps)!)
    cg.fillPath()
    cg.restoreGState()

    // 2. Main glossy Liquid Glass vertical gradient
    cg.saveGState()
    cg.addPath(btnPath)
    cg.clip()
    let bgColors: CFArray
    if newYearTheme {
        bgColors = [
            CGColor(colorSpace: colorSpace, components: [1.00, 0.46, 0.56, 1.0])!, // top bright coral-rose sheen
            CGColor(colorSpace: colorSpace, components: [0.96, 0.22, 0.37, 1.0])!, // upper-mid strawberry crimson
            CGColor(colorSpace: colorSpace, components: [0.88, 0.11, 0.26, 1.0])!, // center rich New Year ruby
            CGColor(colorSpace: colorSpace, components: [0.76, 0.05, 0.21, 1.0])!, // bottom deep carmine
        ] as CFArray
    } else {
        bgColors = [
            CGColor(colorSpace: colorSpace, components: [0.44, 0.77, 1.00, 1.0])!, // top bright sky
            CGColor(colorSpace: colorSpace, components: [0.16, 0.63, 1.00, 1.0])!, // upper-mid
            CGColor(colorSpace: colorSpace, components: [0.06, 0.55, 1.00, 1.0])!, // center
            CGColor(colorSpace: colorSpace, components: [0.02, 0.48, 0.98, 1.0])!, // bottom rich sapphire
        ] as CFArray
    }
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
        CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, newYearTheme ? 0.25 : 0.22])!,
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

    // 2027 New Year inside-glass delicate translucent corner fireworks & golden micro-sparkles (clear of text!)
    if newYearTheme {
        drawGlassFirework(in: cg, center: CGPoint(x: btnRect.minX + 18.0, y: btnRect.minY + 11.5), radius: 6.2, alpha: 0.26)
        drawGlassFirework(in: cg, center: CGPoint(x: btnRect.maxX - 18.0, y: btnRect.minY + 11.5), radius: 6.2, alpha: 0.26)

        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.minX + 36.0, y: btnRect.minY + 10.5), radius: 2.9, color: [1.0, 0.94, 0.72, 0.65])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.maxX - 36.0, y: btnRect.minY + 10.5), radius: 2.7, color: [1.0, 0.94, 0.72, 0.60])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.midX + 4.0, y: btnRect.maxY - 7.5), radius: 2.5, color: [1.0, 0.96, 0.84, 0.52])

        let sparkDots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (btnRect.minX + 86, btnRect.minY + 7.5, 1.15, 0.28),
            (btnRect.midX - 16, btnRect.minY + 7.0, 1.20, 0.24),
            (btnRect.maxX - 72, btnRect.minY + 7.5, 1.15, 0.28),
            (btnRect.maxX - 12, btnRect.midY + 6.0, 1.35, 0.34),
        ]
        for (dx, dy, dr, da) in sparkDots {
            cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.94, 0.78, da])!)
            cg.fillEllipse(in: CGRect(x: dx - dr, y: dy - dr, width: dr * 2, height: dr * 2))
        }
    }
    cg.restoreGState()

    // 3. Outer crisp border + inner Liquid Glass specular rim
    cg.saveGState()
    cg.addPath(btnPath)
    let borderComps: [CGFloat] = newYearTheme ? [0.71, 0.04, 0.19, 1.0] : [0.02, 0.43, 0.92, 1.0]
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: borderComps)!)
    cg.setLineWidth(1.2)
    cg.strokePath()

    let innerRect = btnRect.insetBy(dx: 1.5, dy: 1.5)
    let innerPath = CGPath(roundedRect: innerRect, cornerWidth: cornerRadius - 1.5, cornerHeight: cornerRadius - 1.5, transform: nil)
    cg.addPath(innerPath)
    cg.setLineWidth(1.1)
    cg.replacePathWithStrokedPath()
    cg.clip()
    let rimColors: CFArray
    if newYearTheme {
        rimColors = [
            CGColor(colorSpace: colorSpace, components: [1.00, 0.91, 0.93, 0.88])!,
            CGColor(colorSpace: colorSpace, components: [1.00, 0.76, 0.82, 0.44])!,
            CGColor(colorSpace: colorSpace, components: [1.00, 0.86, 0.90, 0.72])!,
        ] as CFArray
    } else {
        rimColors = [
            CGColor(colorSpace: colorSpace, components: [0.88, 0.96, 1.0, 0.85])!,
            CGColor(colorSpace: colorSpace, components: [0.70, 0.88, 1.0, 0.45])!,
            CGColor(colorSpace: colorSpace, components: [0.82, 0.93, 1.0, 0.72])!,
        ] as CFArray
    }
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
    labelShadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.16)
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
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.16])!)
    cg.fillPath()
    cg.addPath(badgePath)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.58])!)
    cg.setLineWidth(1.0)
    cg.strokePath()
    cg.restoreGState()

    let badgeTextX = badgeRect.midX - badgeTextSize.width / 2.0
    let badgeTextY = badgeRect.midY - badgeTextSize.height / 2.0 + 0.5
    badgeStr.draw(at: NSPoint(x: badgeTextX, y: badgeTextY))

    // 8. 2027 New Year exterior ornaments (Red-Gold Lantern + Slender Gilded Top Arches + Delicate Firework)
    if newYearTheme {
        // Two sleek gilded highlight arches resting cleanly along the top glass rim
        drawGoldRimArch(in: cg, xStart: 80, xEnd: 158, topY: btnRect.maxY - 0.2, archHeight: 2.3)
        drawGoldRimArch(in: cg, xStart: 242, xEnd: 314, topY: btnRect.maxY - 0.2, archHeight: 2.2)

        // Sculptural 3D red-gold lantern hanging gracefully on the top-left corner
        drawNewYearLantern(in: cg, center: CGPoint(x: btnRect.minX + 8.5, y: btnRect.maxY - 4.2))

        // Airy luminous golden-coral firework burst perched on top-right corner
        drawDelicateFireworkAccent(in: cg, center: CGPoint(x: btnRect.maxX - 7.0, y: btnRect.maxY - 0.8))

        // Delicate floating golden 4-point sparkles & subtle pink-gold glint dots along top rim
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.minX + 46.0, y: btnRect.maxY + 4.8), radius: 3.4, color: [0.98, 0.78, 0.22, 0.94])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.maxX - 38.0, y: btnRect.maxY + 5.2), radius: 3.2, color: [0.98, 0.78, 0.22, 0.92])
        drawSparkleStar(in: cg, center: CGPoint(x: btnRect.minX + 162.0, y: btnRect.maxY + 4.6), radius: 2.2, color: [0.98, 0.80, 0.26, 0.80])

        let topDots: [(CGFloat, CGFloat, CGFloat, [CGFloat])] = [
            (btnRect.minX + 60.0, btnRect.maxY + 3.2, 1.3, [0.96, 0.40, 0.52, 0.76]),
            (btnRect.midX + 34.0, btnRect.maxY + 4.0, 1.25, [0.96, 0.40, 0.52, 0.72]),
            (btnRect.maxX - 54.0, btnRect.maxY + 3.4, 1.2, [0.98, 0.78, 0.22, 0.82]),
        ]
        for (dx, dy, dr, col) in topDots {
            cg.setFillColor(CGColor(colorSpace: colorSpace, components: col)!)
            cg.fillEllipse(in: CGRect(x: dx - dr, y: dy - dr, width: dr * 2, height: dr * 2))
        }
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
    try renderButton(spec: spec, outURL: outURL)
    let badgeText = newYearTheme ? "v\(version) · \(spec.newYearBadgeSuffix)" : "v\(version) · Universal 2"
    print("Generated: \(outURL.path) (\(badgeText)\(newYearTheme ? " · New Year 2027" : ""))")
}
