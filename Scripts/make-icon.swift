// Draws the MetricBar app icon and writes Resources/AppIcon.icns.
// Run from the project root:  swift Scripts/make-icon.swift
//
// Design: an aurora-lit squircle holding three open gauge arcs (CPU, GPU,
// memory, in the panel's colours) around a glowing heartbeat line.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: stops)!
}

// Shadow blur and offset ignore the CTM, so they are scaled by hand.
var shadowScale: CGFloat = 1

func drawIcon(_ ctx: CGContext) {
    let k = shadowScale
    // Apple's macOS grid: an 824-point body inset 100 points, with a soft drop shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 28 * k, color: color(0x000000, 0.45))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x0A0D1C))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // Night sky, deep indigo at the top fading to near-black.
    ctx.drawLinearGradient(gradient([color(0x1E1650), color(0x0D1030), color(0x05070F)], [0, 0.55, 1]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Aurora glows.
    let glows: [(CGPoint, CGFloat, UInt32, CGFloat)] = [
        (CGPoint(x: 250, y: 830), 470, 0x22D3EE, 0.30),
        (CGPoint(x: 800, y: 760), 430, 0x818CF8, 0.34),
        (CGPoint(x: 780, y: 190), 420, 0xF472B6, 0.26),
        (CGPoint(x: 210, y: 260), 360, 0x4ADE80, 0.16),
    ]
    for (center, radius, hex, alpha) in glows {
        ctx.drawRadialGradient(gradient([color(hex, alpha), color(hex, 0)]),
                               startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }

    // A glassy sheen across the top half.
    ctx.drawLinearGradient(gradient([color(0xFFFFFF, 0.06), color(0xFFFFFF, 0)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])

    // Gauges: 270° arcs open at the bottom, sweeping clockwise from lower left.
    let center = CGPoint(x: 512, y: 482)
    let sweepStart: CGFloat = 225, sweep: CGFloat = 270
    let rad = { (deg: CGFloat) in deg * .pi / 180 }
    let rings: [(radius: CGFloat, fill: CGFloat, colors: [UInt32])] = [
        (304, 0.80, [0x22D3EE, 0x818CF8]),  // CPU
        (232, 0.58, [0x4ADE80, 0xA3E635]),  // GPU
        (160, 0.70, [0xF472B6, 0xFB923C]),  // memory
    ]
    let lineWidth: CGFloat = 50

    for ring in rings {
        let endAngle = sweepStart - sweep * ring.fill

        // Dim track for the full gauge.
        ctx.saveGState()
        ctx.addArc(center: center, radius: ring.radius, startAngle: rad(sweepStart),
                   endAngle: rad(sweepStart - sweep), clockwise: true)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(color(0xFFFFFF, 0.075))
        ctx.strokePath()
        ctx.restoreGState()

        // Gradient arc with a coloured glow.
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 40 * k, color: color(ring.colors[0], 0.85))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.addArc(center: center, radius: ring.radius, startAngle: rad(sweepStart),
                   endAngle: rad(endAngle), clockwise: true)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ctx.drawLinearGradient(gradient(ring.colors.map { color($0) }),
                               start: CGPoint(x: center.x - ring.radius, y: center.y - ring.radius * 0.7),
                               end: CGPoint(x: center.x + ring.radius, y: center.y + ring.radius * 0.4),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.endTransparencyLayer()
        ctx.restoreGState()

        // A bright bead at the tip, like a live reading.
        let tip = CGPoint(x: center.x + ring.radius * cos(rad(endAngle)),
                          y: center.y + ring.radius * sin(rad(endAngle)))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 18 * k, color: color(0xFFFFFF, 0.9))
        ctx.setFillColor(color(0xFFFFFF, 0.95))
        ctx.fillEllipse(in: CGRect(x: tip.x - 11, y: tip.y - 11, width: 22, height: 22))
        ctx.restoreGState()
    }

    // Heartbeat line in the middle.
    let pulse: [CGPoint] = [
        (-88, 0), (-44, 0), (-26, 22), (-10, -6), (8, 74), (28, -58), (44, 0), (88, 0),
    ].map { CGPoint(x: center.x + $0.0, y: center.y + $0.1) }
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 26 * k, color: color(0x67E8F9, 0.95))
    ctx.addLines(between: pulse)
    ctx.setLineWidth(17)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setStrokeColor(color(0xFFFFFF))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()

    // Hairline rim so the edge reads on dark backgrounds.
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.setLineWidth(3)
    ctx.setStrokeColor(color(0xFFFFFF, 0.12))
    ctx.strokePath()
    ctx.restoreGState()
}

func render(pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let scale = CGFloat(pixels) / CGFloat(size)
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
