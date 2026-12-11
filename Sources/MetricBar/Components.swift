import AppKit
import SwiftUI

/// Timing shared by everything that moves when a new sample arrives.
enum Motion {
    /// Every value that changes on a sample animates with this one curve, so they all finish together.
    /// It must stay short: SwiftUI lays out and redraws the whole panel on each frame of any
    /// animation, and the panel is otherwise idle between samples.
    static let update = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.4)
}

extension EnvironmentValues {
    /// Settings › Animate updates. Off, new samples jump into place and the open panel uses far less CPU.
    @Entry var animatesUpdates = true
}

private struct UpdateAnimation<V: Equatable>: ViewModifier {
    @Environment(\.animatesUpdates) private var animates
    var value: V
    func body(content: Content) -> some View {
        content.animation(animates ? Motion.update : nil, value: value)
    }
}

extension View {
    /// Animates changes of `value` with `Motion.update`, unless updates are set not to animate.
    func animatesOnUpdate<V: Equatable>(_ value: V) -> some View {
        modifier(UpdateAnimation(value: value))
    }
}

// MARK: - Aurora background

/// Deep midnight base with slow-drifting colored glows.
struct AuroraBackground: View {
    var animate: Bool

    /// Each glow drifts between two offsets from the panel's center (y grows downward).
    struct Glow {
        let hex: UInt32
        let opacity: Double
        let size: CGFloat
        let from: CGSize
        let to: CGSize
    }

    static let glows = [
        Glow(hex: 0x22D3EE, opacity: 0.30, size: 360, from: CGSize(width: -150, height: -290), to: CGSize(width: -80, height: -250)),
        Glow(hex: 0x818CF8, opacity: 0.24, size: 320, from: CGSize(width: 90, height: -240), to: CGSize(width: 150, height: -180)),
        Glow(hex: 0xF472B6, opacity: 0.16, size: 360, from: CGSize(width: 70, height: 340), to: CGSize(width: 150, height: 300)),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.inkTop, Palette.inkBottom], startPoint: .top, endPoint: .bottom)
            if animate {
                AuroraLayers()  // drifts in Core Animation, which costs the app no CPU
            } else {
                ForEach(Self.glows.indices, id: \.self) { i in
                    let g = Self.glows[i]
                    Circle()
                        .fill(RadialGradient(colors: [Color(hex: g.hex, opacity: g.opacity), Color(hex: g.hex, opacity: 0)],
                                             center: .center, startRadius: 0, endRadius: g.size / 2))
                        .frame(width: g.size, height: g.size)
                        .offset(g.from)
                }
            }
            LinearGradient(colors: [.white.opacity(0.05), .clear], startPoint: .top, endPoint: .center)
        }
    }
}

/// The aurora glows as radial-gradient layers. A SwiftUI animation that never ends makes SwiftUI
/// lay out and redraw the whole panel on every frame; a Core Animation one is played by the window
/// server instead.
private struct AuroraLayers: NSViewRepresentable {
    func makeNSView(context: Context) -> AuroraLayerView { AuroraLayerView() }
    func updateNSView(_ view: AuroraLayerView, context: Context) {}
}

private final class AuroraLayerView: NSView {
    private var glowLayers: [CAGradientLayer] = []
    private var laidOutSize: CGSize = .zero

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = 22  // the panel's corners: glows mustn't show outside them
        layer?.cornerCurve = .continuous
        for g in AuroraBackground.glows {
            let l = CAGradientLayer()
            l.type = .radial
            l.colors = [NSColor(hex: g.hex, alpha: g.opacity).cgColor, NSColor(hex: g.hex, alpha: 0).cgColor]
            l.startPoint = CGPoint(x: 0.5, y: 0.5)
            l.endPoint = CGPoint(x: 1, y: 1)
            l.bounds = CGRect(x: 0, y: 0, width: g.size, height: g.size)
            layer?.addSublayer(l)
            glowLayers.append(l)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }  // clicks go to the cards above

    override func layout() {
        super.layout()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        // The layer's y axis points up; the offsets are written with y pointing down.
        let point = { (o: CGSize) in CGPoint(x: center.x + o.width, y: center.y - o.height) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (l, g) in zip(glowLayers, AuroraBackground.glows) {
            l.position = point(g.from)
            let drift = CABasicAnimation(keyPath: "position")
            drift.fromValue = NSValue(point: point(g.from))
            drift.toValue = NSValue(point: point(g.to))
            drift.duration = 9
            drift.autoreverses = true
            drift.repeatCount = .infinity
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            l.add(drift, forKey: "drift")
        }
        CATransaction.commit()
    }
}

// MARK: - Card

struct Card<Content: View>: View {
    var title: String
    var trailing: String?
    var trailingColor: Color?
    /// Fill the height offered (used to match the other card in a row).
    var stretch = false
    /// A control shown in place of the trailing text.
    var accessory: AnyView?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.6)
                    .foregroundStyle(.secondary)
                Spacer()
                if let accessory {
                    accessory
                } else if let trailing {
                    Text(trailing)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(trailingColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tertiary))
                }
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: stretch ? .infinity : nil, alignment: .topLeading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.07)))
    }
}

extension View {
    /// A soft coloured shadow for shapes that cover only part of their frame (bars, chart lines).
    /// In a live window a plain `.shadow` stretches such a shape to fill its whole frame;
    /// rasterising it first gives the shadow a full-frame layer, which stays put.
    func glow(_ color: Color, radius: CGFloat) -> some View {
        drawingGroup().shadow(color: color, radius: radius)
    }
}

// MARK: - Ring gauge

struct RingGauge: View {
    var value: Double
    var colors: [Color]
    var title: String
    var subtitle: String
    var animateIn: Bool
    var size: CGFloat = 108

    @State private var shown = false
    private var line: CGFloat { size * 0.093 }

    private var display: Double { shown ? max(0, min(1, value)) : 0 }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                ticks
                Circle().stroke(.white.opacity(0.06), lineWidth: line)
                Circle()
                    .trim(from: 0, to: max(display, 0.003))
                    .stroke(AngularGradient(colors: colors, center: .center,
                                            startAngle: .zero, endAngle: .degrees(360 * max(display, 0.05))),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[0].opacity(0.55), radius: 9)
                Circle()  // bright tip at the end of the arc
                    .fill(.white)
                    .frame(width: 4, height: 4)
                    .shadow(color: colors[1], radius: 3)
                    .offset(y: -size / 2)
                    .rotationEffect(.degrees(360 * display))
                    .opacity(display > 0.03 ? 0.95 : 0)
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(Int((display * 100).rounded()))")
                            .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: display))
                        Text("%")
                            .font(.system(size: size * 0.13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Text(title)
                        .font(.system(size: 9.5, weight: .heavy))
                        .tracking(2.2)
                        .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                }
            }
            .frame(width: size, height: size)
            .padding(9)
            Text(subtitle)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .animatesOnUpdate(value)
        .onAppear {
            if animateIn {
                withAnimation(.spring(response: 1.1, dampingFraction: 0.8).delay(0.12)) { shown = true }
            } else {
                shown = true
            }
        }
    }

    private var ticks: some View {
        ForEach(0..<48, id: \.self) { i in
            Capsule()
                .fill(.white.opacity(i % 4 == 0 ? 0.22 : 0.08))
                .frame(width: 1.5, height: i % 4 == 0 ? 5 : 3)
                .offset(y: -(size / 2 + line / 2 + 6))
                .rotationEffect(.degrees(Double(i) / 48 * 360))
        }
    }
}

// MARK: - Charts

/// Midpoint quadratic smoothing: soft curves that never overshoot the data.
func smoothPath(_ pts: [CGPoint]) -> Path {
    Path { p in
        p.move(to: pts[0])
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            p.addQuadCurve(to: mid, control: pts[i - 1])
        }
        p.addLine(to: pts.last!)
    }
}

// MARK: - Throughput (network & disk)

/// Inbound traffic rises above the center line, outbound mirrors below it.
struct MirrorChart: View {
    var inbound: [Double]
    var outbound: [Double]
    var inColor: Color
    var outColor: Color
    var capacity: Int
    var floor: Double  // minimum full-scale value, so idle noise stays flat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, mid = geo.size.height / 2
            let peak = max(floor, inbound.max() ?? 0, outbound.max() ?? 0)
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: mid))
                    p.addLine(to: CGPoint(x: w, y: mid))
                }
                .stroke(.white.opacity(0.1), lineWidth: 1)
                // Like the ↑/↓ arrows: upload and write rise above the line, download and read hang below.
                half(outbound, peak: peak, width: w, mid: mid, direction: -1, color: outColor)
                half(inbound, peak: peak, width: w, mid: mid, direction: 1, color: inColor)
            }
        }
    }

    @ViewBuilder
    private func half(_ values: [Double], peak: Double, width: CGFloat, mid: CGFloat,
                      direction: CGFloat, color: Color) -> some View {
        if values.count > 1 {
            let offset = capacity - values.count
            let pts = values.enumerated().map { i, v in
                CGPoint(x: width * CGFloat(i + offset) / CGFloat(capacity - 1),
                        y: mid + direction * (mid - 1) * CGFloat(min(1, v / peak)))
            }
            let line = smoothPath(pts)
            var area = line
            let _ = area.addLines([CGPoint(x: pts.last!.x, y: mid), CGPoint(x: pts.first!.x, y: mid)])
            area.fill(LinearGradient(colors: [color.opacity(0.05), color.opacity(0.45)],
                                     startPoint: direction < 0 ? .bottom : .top,
                                     endPoint: direction < 0 ? .top : .bottom))
            line.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .glow(color.opacity(0.6), radius: 3)
        }
    }
}

struct IORow: View {
    var symbol: String
    var title: String
    var inLabel: String
    var outLabel: String
    var rates: Rates
    var inHistory: [Double]
    var outHistory: [Double]
    var inColor: Color
    var outColor: Color
    var floor: Double

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 4)
                rate(inLabel, rates.inbound, inColor)
                rate(outLabel, rates.outbound, outColor)
            }
            MirrorChart(inbound: inHistory, outbound: outHistory, inColor: inColor, outColor: outColor,
                        capacity: Monitor.capacity, floor: floor)
                .frame(minHeight: 22, maxHeight: .infinity)
        }
    }

    private func rate(_ label: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Text(label).font(.system(size: 10, weight: .heavy)).foregroundStyle(color)
            Text(rateText(value)).font(.system(size: 11, weight: .semibold)).monospacedDigit()
        }
        .frame(minWidth: 74, alignment: .trailing)
    }
}

// MARK: - Top apps

/// One app: icon, name and value over a bar filled to its share.
struct AppRow: View {
    var app: AppUsage
    var value: String
    var level: Double  // 0...1
    var colors: [Color]

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 17, height: 17)
            Text(app.name)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.leading, 5)
        .padding(.trailing, 8)
        .frame(height: 24)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.035))
                FillBar(fraction: level)
                    .fill(LinearGradient(colors: [colors[0].opacity(0.16), colors[1].opacity(0.42)],
                                         startPoint: .leading, endPoint: .trailing))
                FillBar(fraction: level)  // a crisp edge where the fill ends
                    .stroke(LinearGradient(colors: [colors[0].opacity(0), colors[1].opacity(0.8)],
                                           startPoint: .leading, endPoint: .trailing), lineWidth: 1)
            }
        }
        .animatesOnUpdate(level)
    }

    @ViewBuilder
    private var icon: some View {
        if let bundle = app.bundlePath {
            Image(nsImage: AppIcons.icon(for: bundle)).resizable().interpolation(.high)
        } else {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(.white.opacity(0.1))
                .overlay(
                    Image(systemName: app.isSystem ? "gearshape.fill" : "terminal.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                )
                .padding(1)
        }
    }
}

/// A rounded bar filled from the left to `fraction` of the width.
struct FillBar: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let w = max(min(14, rect.width), rect.width * CGFloat(max(0, min(1, fraction))))
        return RoundedRectangle(cornerRadius: 7, style: .continuous)
            .path(in: CGRect(x: rect.minX, y: rect.minY, width: w, height: rect.height))
    }
}

// MARK: - Sensors

struct SensorTile: View {
    var symbol: String
    var title: String
    var value: String
    var detail: String
    var level: Double?  // 0...1, nil hides the bar
    var colors: [Color]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1.2)
            }
            .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            LevelBar(level: level ?? 0, colors: colors).opacity(level == nil ? 0.3 : 1)
            Text(detail)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.06)))
        .animatesOnUpdate(level)
    }
}

/// Full-width gradient revealed up to `level`, so higher values reach hotter colors.
struct LevelBar: View {
    var level: Double
    var colors: [Color]

    var body: some View {
        ZStack {
            Capsule().fill(.white.opacity(0.07))
            FillCapsule(fraction: level, axis: .horizontal)
                .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                .glow(colors[0].opacity(0.5), radius: 3)
        }
        .frame(height: 4)
    }
}

/// A capsule filling `fraction` of its rect from the bottom (vertical) or the left (horizontal).
/// Drawn from the rect it is given, so it needs no GeometryReader, and it animates smoothly.
struct FillCapsule: Shape {
    var fraction: Double
    var axis: Axis

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let f = CGFloat(max(0, min(1, fraction)))
        let filled: CGRect
        switch axis {
        case .vertical:
            let h = max(min(4, rect.height), rect.height * f)
            filled = CGRect(x: rect.minX, y: rect.maxY - h, width: rect.width, height: h)
        case .horizontal:
            let w = max(min(4, rect.width), rect.width * f)
            filled = CGRect(x: rect.minX, y: rect.minY, width: w, height: rect.height)
        }
        return Capsule().path(in: filled)
    }
}

// MARK: - Core equalizer

/// One glowing bar per logical core; busy cores climb into hotter colors.
struct CoreEqualizer: View {
    var loads: [Double]
    var clusters: [CoreCluster]  // fastest first; ignored if it doesn't match `loads`
    var barHeight: CGFloat = 38

    private struct Group: Identifiable {
        let id: Int
        let name: String
        let colors: [Color]
        let loads: [Double]
        var average: Double { loads.isEmpty ? 0 : loads.reduce(0, +) / Double(loads.count) }
    }

    private var groups: [Group] {
        let all = clusters.flatMap(\.cpus)
        guard clusters.count > 1, all.count == loads.count, all.allSatisfy({ loads.indices.contains($0) }) else {
            return [Group(id: 0, name: "", colors: Palette.heat, loads: loads)]
        }
        return clusters.enumerated().map { i, cluster in
            Group(id: i, name: cluster.name, colors: Palette.coreTiers[min(i, Palette.coreTiers.count - 1)],
                  loads: cluster.cpus.map { loads[$0] })
        }
    }

    var body: some View {
        let groups = groups
        let dense = loads.count > 20
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .bottom, spacing: dense ? 2 : 3.5) {
                ForEach(groups) { group in
                    if group.id > 0 { Color.clear.frame(width: 5) }
                    ForEach(Array(group.loads.enumerated()), id: \.offset) { _, load in
                        bar(load, colors: group.colors)
                    }
                }
            }
            .frame(minHeight: barHeight, maxHeight: .infinity)
            .animatesOnUpdate(loads)

            if groups.count > 1 {
                HStack(spacing: 14) {
                    ForEach(groups) { group in
                        HStack(spacing: 5) {
                            Circle()
                                .fill(LinearGradient(colors: group.colors, startPoint: .bottom, endPoint: .top))
                                .frame(width: 7, height: 7)
                            Text("\(group.loads.count) \(group.name)")
                                .foregroundStyle(.secondary)
                            Text(percentText(group.average))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .contentTransition(.numericText())
                        }
                        .lineLimit(1)
                    }
                }
                .font(.system(size: 10.5, weight: .medium))
                .animatesOnUpdate(loads)
            }
        }
    }

    private func bar(_ load: Double, colors: [Color]) -> some View {
        ZStack {
            Capsule().fill(.white.opacity(0.06))
            FillCapsule(fraction: load, axis: .vertical)
                .fill(LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top))
                .glow(colors[0].opacity(0.15 + 0.4 * load), radius: 4)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Memory bar

struct MemorySegment: Identifiable {
    let id: String
    let bytes: UInt64
    let color: Color
}

struct MemoryBar: View {
    var segments: [MemorySegment]
    var total: UInt64

    var body: some View {
        GeometryReader { g in
            let spacing: CGFloat = 2
            let usable = g.size.width - spacing * CGFloat(segments.count - 1)
            HStack(spacing: spacing) {
                ForEach(segments) { s in
                    Rectangle()
                        .fill(s.color)
                        .frame(width: max(0, usable * CGFloat(Double(s.bytes) / Double(max(total, 1)))))
                }
            }
            .clipShape(Capsule())
            .shadow(color: Palette.app.opacity(0.35), radius: 6)
        }
        .frame(height: 10)
        .animatesOnUpdate(segments.map(\.bytes))
    }
}

// MARK: - Small pieces

struct PulseDot: View {
    var color: Color
    var animate: Bool

    var body: some View {
        if animate {
            PulseLayers(color: NSColor(color))
                .frame(width: 30, height: 30)
                .padding(-9)  // room for the ripple without taking more space in the layout
        } else {
            Circle().fill(color).frame(width: 8, height: 8).shadow(color: color, radius: 4)
                .frame(width: 12, height: 12)
        }
    }
}

/// A dot with a ripple that repeats every 1.8 s, played by Core Animation (see `AuroraLayers`).
private struct PulseLayers: NSViewRepresentable {
    var color: NSColor

    func makeNSView(context: Context) -> PulseLayerView { PulseLayerView() }
    func updateNSView(_ view: PulseLayerView, context: Context) { view.color = color }
}

private final class PulseLayerView: NSView {
    private let ripple = CALayer()
    private let dot = CALayer()

    var color: NSColor = .clear {
        didSet {
            guard color != oldValue else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.4)
            ripple.backgroundColor = color.withAlphaComponent(0.6).cgColor
            dot.backgroundColor = color.cgColor
            dot.shadowColor = color.cgColor
            CATransaction.commit()
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for l in [ripple, dot] {
            l.bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
            l.cornerRadius = 4
            layer?.addSublayer(l)
        }
        dot.shadowOpacity = 1
        dot.shadowRadius = 2  // a CALayer shadow radius reads about twice as soft as SwiftUI's
        dot.shadowOffset = .zero

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = 2.6
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.8
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 1.8
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ripple.opacity = 0
        ripple.add(group, forKey: "pulse")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ripple.position = CGPoint(x: bounds.midX, y: bounds.midY)
        dot.position = ripple.position
        CATransaction.commit()
    }
}

struct Chip: View {
    var symbol: String
    var text: String
    var color: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(color.opacity(0.14)))
        .overlay(Capsule().strokeBorder(color.opacity(0.22)))
    }
}

struct IconButton: View {
    var symbol: String
    var help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.white.opacity(hovering ? 0.15 : 0.06)))
                .overlay(Circle().strokeBorder(.white.opacity(hovering ? 0.18 : 0.06)))
                .foregroundStyle(hovering ? .primary : .secondary)
                .scaleEffect(hovering ? 1.06 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .help(help)
    }
}
