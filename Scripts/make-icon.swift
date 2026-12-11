// Draws the MetricBar app icon and writes Resources/AppIcon.icns and Resources/AppIcon.png.
// Run from the project root:  swift Scripts/make-icon.swift
//
// Design: one bold gauge ring in the panel's aurora colours (cyan → indigo → pink)
// around three equalizer bars, on a deep night-blue squircle. Simple enough to read at 16 px.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: stops)!
}

/// The colour a fraction `t` of the way along a list of evenly spaced stops.
func sweepColor(_ stops: [UInt32], _ t: CGFloat) -> CGColor {
    func channel(_ v: UInt32, _ shift: UInt32) -> CGFloat { CGFloat((v >> shift) & 0xFF) / 255 }
    let x = max(0, min(1, t)) * CGFloat(stops.count - 1)
    let i = min(Int(x), stops.count - 2), f = x - CGFloat(i)
    let a = stops[i], b = stops[i + 1]
    let mix = { (s: UInt32) in channel(a, s) + (channel(b, s) - channel(a, s)) * f }
    return CGColor(srgbRed: mix(16), green: mix(8), blue: mix(0), alpha: 1)
}

func radians(_ degrees: CGFloat) -> CGFloat { degrees * .pi / 180 }

// Shadow blur and offset ignore the CTM, so they are scaled by hand.
var shadowScale: CGFloat = 1

func drawIcon(_ ctx: CGContext) {
    let k = shadowScale
    // Apple's macOS grid: an 824-point body inset 100 points, with a soft drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 28 * k, color: color(0x000000, 0.4))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x070A18))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // Night sky with two faint aurora glows in opposite corners.
    ctx.drawLinearGradient(gradient([color(0x1A1F4A), color(0x070A18)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    for (center, radius, hex, alpha) in [(CGPoint(x: 220, y: 860), CGFloat(420), UInt32(0x22D3EE), CGFloat(0.22)),
                                         (CGPoint(x: 860, y: 160), 420, 0xF472B6, 0.18)] {
        ctx.drawRadialGradient(gradient([color(hex, alpha), color(hex, 0)]),
                               startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    // The gauge: a dim full track, then a 270° arc clockwise from 12 o'clock.
    let center = CGPoint(x: 512, y: 512), radius: CGFloat = 268, width: CGFloat = 96
    let start: CGFloat = 90, sweep: CGFloat = 270
    let stops: [UInt32] = [0x22D3EE, 0x818CF8, 0xF472B6]

    ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(color(0xFFFFFF, 0.08))
    ctx.strokePath()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 46 * k, color: color(0x818CF8, 0.75))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    // Core Graphics has no conic gradient, so the arc is drawn as thin slices, each slightly overlapping the next.
    let slices = 360
    ctx.setLineWidth(width)
    for i in 0..<slices {
        let t0 = CGFloat(i) / CGFloat(slices), t1 = CGFloat(i + 1) / CGFloat(slices)
        ctx.addArc(center: center, radius: radius, startAngle: radians(start - sweep * t0),
                   endAngle: radians(start - sweep * t1 - 0.5), clockwise: true)
        ctx.setStrokeColor(sweepColor(stops, (t0 + t1) / 2))
        ctx.strokePath()
    }
    for (t, angle) in [(CGFloat(0), start), (1, start - sweep)] {  // round caps
        let p = CGPoint(x: center.x + radius * cos(radians(angle)), y: center.y + radius * sin(radians(angle)))
        ctx.setFillColor(sweepColor(stops, t))
        ctx.fillEllipse(in: CGRect(x: p.x - width / 2, y: p.y - width / 2, width: width, height: width))
    }
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // Three equalizer bars in the middle, like the panel's core meters.
    let barWidth: CGFloat = 54, gap: CGFloat = 30, floor: CGFloat = 512 - 125
    for (i, height) in [CGFloat(150), 250, 190].enumerated() {
        let x = 512 - barWidth * 1.5 - gap + CGFloat(i) * (barWidth + gap)
        let bar = CGRect(x: x, y: floor, width: barWidth, height: height)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 26 * k, color: color(0x67E8F9, 0.6))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(gradient([color(0xA5F3FC), color(0xFFFFFF)]),
                               start: CGPoint(x: bar.midX, y: bar.minY), end: CGPoint(x: bar.midX, y: bar.maxY), options: [])
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    ctx.restoreGState()

    // Hairline rim so the edge reads on dark backgrounds.
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.setLineWidth(3)
    ctx.setStrokeColor(color(0xFFFFFF, 0.14))
    ctx.strokePath()
}

func render(pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    shadowScale = scale
    drawIcon(ctx)
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(url.path)") }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let resources = root.appendingPathComponent("Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    writePNG(render(pixels: points), to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    writePNG(render(pixels: points * 2), to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
writePNG(render(pixels: 1024), to: resources.appendingPathComponent("AppIcon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote Resources/AppIcon.icns and Resources/AppIcon.png")
