import AppKit
import SwiftUI

/// `MetricBar --render <folder>` writes PNG previews of the panel and every menu bar style.
@MainActor
enum PreviewRenderer {
    static func render(to dir: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let model = Monitor()
        model.machineName = "My Mac"  // keep the owner's computer name out of shared screenshots
        model.sample()
        Thread.sleep(forTimeInterval: 0.5)
        model.sample()
        model.fillPreviewHistory()

        writeView(PanelView(model: model, animateIn: false), to: dir.appending(path: "panel.png"))
        writeView(PanelView(model: model, animateIn: false, showSettings: true), to: dir.appending(path: "settings.png"))

        for style in BarStyle.allCases {
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                let image = StatusRenderer.image(style: style, blocks: model.statusBlocks(Set(MetricKind.allCases)))
                writeMenuBar(image, appearance: appearance, dark: name == "dark",
                             to: dir.appending(path: "menubar-\(style.rawValue)-\(name).png"))
            }
        }
        print("Wrote previews to \(dir.path)")
    }

    private static func writeView<V: View>(_ view: V, to url: URL) {
        let renderer = ImageRenderer(content: view.environment(\.controlActiveState, .key))
        renderer.scale = 2
        guard let hdr = renderer.cgImage else { return print("Could not render \(url.lastPathComponent)") }
        // ImageRenderer can hand back an HDR image, which looks washed out in most viewers. Convert to 8-bit sRGB.
        guard let ctx = CGContext(data: nil, width: hdr.width, height: hdr.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(hdr, in: CGRect(x: 0, y: 0, width: hdr.width, height: hdr.height))
        guard let cg = ctx.makeImage() else { return }
        try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func writeMenuBar(_ image: NSImage, appearance: NSAppearance.Name, dark: Bool, to url: URL) {
        let size = NSSize(width: image.size.width + 24, height: 24)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 3), pixelsHigh: Int(size.height * 3),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            (dark ? NSColor(hex: 0x23232B) : NSColor(hex: 0xEDEDF0)).setFill()
            NSRect(origin: .zero, size: size).fill()
            image.draw(in: NSRect(x: 12, y: 1, width: image.size.width, height: image.size.height))
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
