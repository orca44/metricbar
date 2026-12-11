import AppKit

/// One metric in the menu bar.
enum StatusBlock {
    case percent(label: String, value: Double, history: [Double], dark: NSColor, light: NSColor)
    /// `history` is download speed scaled to 0...1.
    case throughput(down: Double, up: Double, history: [Double])
}

extension Monitor {
    func statusBlocks(_ kinds: Set<MetricKind>? = nil) -> [StatusBlock] {
        let kinds = kinds ?? menuMetrics
        return MetricKind.allCases.filter(kinds.contains).map { kind in
            switch kind {
            case .cpu: .percent(label: "CPU", value: cpu.total, history: cpuHistory, dark: Swatch.cpuDark, light: Swatch.cpuLight)
            case .gpu: .percent(label: "GPU", value: gpu.utilization, history: gpuHistory, dark: Swatch.gpuDark, light: Swatch.gpuLight)
            case .mem: .percent(label: "MEM", value: memory.fraction, history: memHistory, dark: Swatch.memDark, light: Swatch.memLight)
            case .net: .throughput(down: net.inbound, up: net.outbound, history: scaled(netDownHistory, floor: 100_000))
            }
        }
    }

    /// Fixed sample values for the style previews in Settings.
    func previewBlocks() -> [StatusBlock] {
        let wave: [Double] = (0..<24).map { (i: Int) -> Double in
            let t = Double(i)
            let slow: Double = 0.15 * sin(t / 2.5)
            let fast: Double = 0.1 * sin(t * 1.3)
            return 0.3 + slow + fast
        }
        let flat: [Double] = (0..<24).map { (i: Int) -> Double in 0.38 + 0.03 * sin(Double(i) / 4) }
        return MetricKind.allCases.filter(menuMetrics.contains).map { kind in
            switch kind {
            case .cpu: .percent(label: "CPU", value: 0.23, history: wave, dark: Swatch.cpuDark, light: Swatch.cpuLight)
            case .gpu: .percent(label: "GPU", value: 0.12, history: wave.reversed(), dark: Swatch.gpuDark, light: Swatch.gpuLight)
            case .mem: .percent(label: "MEM", value: 0.41, history: flat, dark: Swatch.memDark, light: Swatch.memLight)
            case .net: .throughput(down: 4_200_000, up: 310_000, history: wave)
            }
        }
    }
}

private func scaled(_ values: [Double], floor: Double) -> [Double] {
    let peak = max(floor, values.max() ?? 0)
    return values.map { $0 / peak }
}

/// Draws the menu bar item as an image in one of the three `BarStyle`s.
enum StatusRenderer {
    static let height: CGFloat = 22
    private static let sparkSamples = 24

    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
    private static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .heavy)
    private static let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
    private static let classicValueFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    private static let classicLabelFont = NSFont.systemFont(ofSize: 9, weight: .heavy)

    static func image(style: BarStyle, blocks: [StatusBlock]) -> NSImage {
        let widths = blocks.map { width(of: $0, style: style) }
        let gap: CGFloat = style == .classic ? 6 : 5
        let total = widths.reduce(0, +) + gap * CGFloat(max(0, blocks.count - 1))

        let image = NSImage(size: NSSize(width: ceil(max(total, 1)), height: height), flipped: false) { _ in
            // Resolved at draw time, so the colors follow the menu bar's light/dark appearance.
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            var x: CGFloat = 0
            for (block, w) in zip(blocks, widths) {
                draw(block, style: style, x: x, dark: dark)
                x += w + gap
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Layout

    private static func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Widths are fixed per style (sized for the widest value), so the item never shifts as numbers move.
    private static func width(of block: StatusBlock, style: BarStyle) -> CGFloat {
        switch block {
        case .percent:
            switch style {
            case .pulse: 26 + 4 + textWidth("100%", valueFont)
            case .rings: 15 + 4 + textWidth("100%", valueFont)
            case .classic: textWidth("MEM", classicLabelFont) + 3 + textWidth("100%", classicValueFont)
            }
        case .throughput:
            (style == .pulse ? 26 + 4 : 0) + textWidth("↓888M", rateFont)
        }
    }

    // MARK: - Drawing

    private static func draw(_ block: StatusBlock, style: BarStyle, x: CGFloat, dark: Bool) {
        switch block {
        case let .percent(label, value, history, darkColor, lightColor):
            let color = dark ? darkColor : lightColor
            switch style {
            case .pulse:
                let rect = NSRect(x: x, y: 4, width: 26, height: 14)
                drawSparkline(Array(history.suffix(sparkSamples)), in: rect, color: color)
                drawStack(label, value, x: rect.maxX + 4, color: color)
            case .rings:
                let rect = NSRect(x: x + 0.5, y: (height - 14) / 2, width: 14, height: 14)
                drawRing(value, in: rect, color: color)
                drawStack(label, value, x: rect.maxX + 4.5, color: color)
            case .classic:
                NSAttributedString(string: label, attributes: [.font: classicLabelFont, .foregroundColor: color])
                    .draw(at: NSPoint(x: x, y: 5.5))
                NSAttributedString(string: percentText(value),
                                   attributes: [.font: classicValueFont, .foregroundColor: NSColor.labelColor])
                    .draw(at: NSPoint(x: x + textWidth("MEM", classicLabelFont) + 3, y: 3))
            }

        case let .throughput(down, up, history):
            let downColor = dark ? Swatch.downDark : Swatch.downLight
            let upColor = dark ? Swatch.upDark : Swatch.upLight
            var tx = x
            if style == .pulse {
                let rect = NSRect(x: x, y: 4, width: 26, height: 14)
                drawSparkline(Array(history.suffix(sparkSamples)), in: rect, color: downColor)
                tx = rect.maxX + 4
            }
            drawRate("↓", down, color: downColor, at: NSPoint(x: tx, y: 10))
            drawRate("↑", up, color: upColor, at: NSPoint(x: tx, y: -0.5))
        }
    }

    private static func drawRate(_ arrow: String, _ value: Double, color: NSColor, at point: NSPoint) {
        let text = NSMutableAttributedString(string: arrow, attributes: [.font: rateFont, .foregroundColor: color])
        text.append(NSAttributedString(string: compactRate(value),
                                       attributes: [.font: rateFont, .foregroundColor: NSColor.labelColor]))
        text.draw(at: point)
    }

    /// Tiny colored label over the percentage.
    private static func drawStack(_ label: String, _ value: Double, x: CGFloat, color: NSColor) {
        NSAttributedString(string: label, attributes: [.font: labelFont, .foregroundColor: color, .kern: 0.6])
            .draw(at: NSPoint(x: x, y: 12))
        NSAttributedString(string: percentText(value), attributes: [.font: valueFont, .foregroundColor: NSColor.labelColor])
            .draw(at: NSPoint(x: x, y: -0.5))
    }

    private static func drawSparkline(_ values: [Double], in rect: NSRect, color: NSColor) {
        let frame = NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5)
        NSColor.labelColor.withAlphaComponent(0.09).setFill()
        frame.fill()
        guard values.count > 1 else { return }

        let inner = rect.insetBy(dx: 2, dy: 2)
        let offset = sparkSamples - values.count  // right-align while history fills up
        let points = values.enumerated().map { i, v in
            NSPoint(x: inner.minX + inner.width * CGFloat(i + offset) / CGFloat(sparkSamples - 1),
                    y: inner.minY + inner.height * CGFloat(max(0, min(1, v))))
        }

        let line = smoothPath(points)
        let area = line.copy() as! NSBezierPath
        area.line(to: NSPoint(x: points.last!.x, y: rect.minY))
        area.line(to: NSPoint(x: points.first!.x, y: rect.minY))
        area.close()

        NSGraphicsContext.saveGraphicsState()
        frame.addClip()
        NSGradient(starting: color.withAlphaComponent(0.0), ending: color.withAlphaComponent(0.55))?
            .draw(in: area, angle: 90)
        NSGraphicsContext.restoreGraphicsState()

        color.setStroke()
        line.lineWidth = 1.3
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        line.stroke()

        color.setFill()
        let p = points.last!
        NSBezierPath(ovalIn: NSRect(x: p.x - 1.6, y: p.y - 1.6, width: 3.2, height: 3.2)).fill()
    }

    private static func drawRing(_ value: Double, in rect: NSRect, color: NSColor) {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let radius = rect.width / 2 - 1.4

        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = 2.6
        NSColor.labelColor.withAlphaComponent(0.16).setStroke()
        track.stroke()

        let v = max(0.02, min(1, value))
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * v, clockwise: true)
        arc.lineWidth = 2.6
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }

    /// Midpoint quadratic smoothing: never overshoots the data, so 0% stays at the floor.
    private static func smoothPath(_ pts: [NSPoint]) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: pts[0])
        for i in 1..<pts.count {
            let mid = NSPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            path.curve(to: mid, controlPoint: pts[i - 1])
        }
        path.line(to: pts.last!)
        return path
    }
}
