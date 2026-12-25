import ServiceManagement
import SwiftUI

/// The dropdown shown when you click the menu bar item.
struct PanelView: View {
    static let width: CGFloat = 620

    @ObservedObject var model: Monitor
    var animateIn = true

    @State private var showSettings: Bool
    @State private var appeared: Bool
    @Namespace private var sortNamespace

    init(model: Monitor, animateIn: Bool = true, showSettings: Bool = false) {
        self.model = model
        self.animateIn = animateIn
        _showSettings = State(initialValue: showSettings)
        _appeared = State(initialValue: !animateIn)
    }

    var body: some View {
        VStack(spacing: 12) {
            header.entrance(0, appeared)
            rings.entrance(1, appeared)
            // Two rows; the cards in each row share the taller card's height.
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 12) {  // right now: what the CPU and memory rings are made of
                    coresCard
                    memoryCard
                }
                .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: 12) {  // what's using the machine, and what it's moving
                    topAppsCard
                    ioCard
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .entrance(2, appeared)
            if model.showSensors {
                sensorsCard.entrance(3, appeared)
            }
            footer.entrance(4, appeared)
        }
        .padding(16)
        .frame(width: PanelView.width)
        .background(AuroraBackground(animate: animateIn))
        .overlay {
            if showSettings {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.45)
                        .onTapGesture { toggleSettings() }
                        .transition(.opacity)
                    SettingsSheet(model: model, done: toggleSettings)
                        .padding(10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .environment(\.animatesUpdates, model.animateUpdates)
        .onAppear { if animateIn { appeared = true } }
    }

    private func toggleSettings() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { showSettings.toggle() }
    }

    // MARK: - Header

    private var mood: (title: String, color: Color) {
        if model.pressure == .critical { return ("Memory is critical", Palette.hot) }
        if model.pressure == .warning || model.memory.fraction > 0.9 { return ("Memory is tight", Palette.warm) }
        if model.thermal == .serious || model.thermal == .critical || (model.sensors?.chip ?? 0) >= 90 {
            return ("Running hot", Palette.hot)
        }
        let load = max(model.cpu.total, model.gpu.utilization)
        switch load {
        case ..<0.25: return ("All calm", Palette.calm)
        case ..<0.6: return ("Busy", Palette.busy)
        default: return ("Working hard", Palette.mem[1])
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    PulseDot(color: mood.color, animate: animateIn)
                    Text(mood.title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .contentTransition(.interpolate)
                        .animation(.easeInOut, value: mood.title)
                }
                Text("\(model.machineName) · up \(model.uptimeText)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(Palette.hot).frame(width: 5, height: 5).shadow(color: Palette.hot, radius: 3)
                Text("LIVE · \(Int(model.interval))s")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.2)
                    .monospacedDigit()
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.06)))
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Rings

    private var rings: some View {
        let gpuDetail: String = {
            var text = "\(gigabytes(model.gpu.memoryInUse)) in use"
            if let watts = model.sensors?.gpuWatts { text += String(format: " · %.1f W", watts) }
            return text
        }()
        return HStack(spacing: 0) {
            RingGauge(value: model.cpu.total, colors: Palette.cpu, title: "CPU",
                      subtitle: "user \(percentText(model.cpu.user)) · sys \(percentText(model.cpu.system))",
                      animateIn: animateIn)
                .frame(maxWidth: .infinity)
            RingGauge(value: model.gpu.utilization, colors: Palette.gpu, title: "GPU",
                      subtitle: gpuDetail, animateIn: animateIn)
                .frame(maxWidth: .infinity)
            RingGauge(value: model.memory.fraction, colors: Palette.mem, title: "MEMORY",
                      subtitle: "\(gigabytes(model.memory.used)) of \(Int(Double(model.memory.total) / 1_073_741_824)) GB",
                      animateIn: animateIn)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Cards

    private var topAppsCard: some View {
        let apps = model.topApps
        let sort = model.appSort
        let colors = sort == .cpu ? Palette.cpu : Palette.mem
        // CPU bars are out of one full core (or the leader, if it uses more); memory bars are out of the leader.
        let scale: Double = switch sort {
        case .cpu: max(1, apps.first?.cpu ?? 0)
        case .memory: max(1, Double(apps.first?.memory ?? 0))
        }
        return Card(title: "Top Apps", stretch: true, accessory: AnyView(sortToggle)) {
            if apps.isEmpty {
                Text("Measuring…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 4) {
                    ForEach(apps) { app in
                        let amount = sort == .cpu ? app.cpu : Double(app.memory)
                        AppRow(app: app, value: sort == .cpu ? cpuText(app.cpu) : memoryText(app.memory),
                               level: amount / scale, colors: colors)
                            .transition(.opacity)
                    }
                }
                .animatesOnUpdate(apps.map(\.id))
            }
        }
    }

    /// CPU / MEM switch in the Top Apps header.
    private var sortToggle: some View {
        HStack(spacing: 0) {
            ForEach(AppSort.allCases) { option in
                let selected = option == model.appSort
                Text(option.short)
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(selected ? Palette.inkBottom : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background {
                        if selected {
                            Capsule()
                                .fill(LinearGradient(colors: option == .cpu ? Palette.cpu : Palette.mem,
                                                     startPoint: .leading, endPoint: .trailing))
                                .matchedGeometryEffect(id: "appSort", in: sortNamespace)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { model.appSort = option }
                    }
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.06)))
        .help("Sort by CPU or memory")
    }

    private var coresCard: some View {
        Card(title: "Cores", trailing: "\(model.cores.count) cores", stretch: true) {
            CoreEqualizer(loads: model.cores, clusters: model.coreClusters)
                .frame(maxHeight: .infinity)  // grows to match Memory
        }
    }

    private var memoryCard: some View {
        let m = model.memory
        let free = m.total > m.used + m.cached ? m.total - m.used - m.cached : 0
        let segments = [
            MemorySegment(id: "App", bytes: m.app, color: Palette.app),
            MemorySegment(id: "Wired", bytes: m.wired, color: Palette.wired),
            MemorySegment(id: "Compressed", bytes: m.compressed, color: Palette.compressed),
            MemorySegment(id: "Cached", bytes: m.cached, color: Palette.cached),
            MemorySegment(id: "Free", bytes: free, color: Palette.free),
        ]
        let pressureColor: Color = switch model.pressure {
        case .normal: Palette.calm
        case .warning: Palette.warm
        case .critical: Palette.hot
        }
        return Card(title: "Memory", trailing: "Pressure · \(model.pressure.title)", trailingColor: pressureColor, stretch: true) {
            MemoryBar(segments: segments, total: m.total)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())],
                      alignment: .leading, spacing: 6) {
                ForEach(segments) { legendRow($0.id, $0.color, gigabytes($0.bytes)) }
                legendRow("Swap", .white.opacity(0.25), gigabytes(m.swapUsed))
            }
        }
    }

    private func legendRow(_ name: String, _ color: Color, _ value: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7)
            Text(name).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Text(value).monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
    }

    private var ioCard: some View {
        Card(title: "Network & Disk", stretch: true) {
            IORow(symbol: "network", title: "Network", inLabel: "↓", outLabel: "↑", rates: model.net,
                  inHistory: model.netDownHistory, outHistory: model.netUpHistory,
                  inColor: Palette.netDown, outColor: Palette.netUp, floor: 100_000)
            IORow(symbol: "internaldrive", title: "Disk", inLabel: "R", outLabel: "W", rates: model.disk,
                  inHistory: model.diskReadHistory, outHistory: model.diskWriteHistory,
                  inColor: Palette.diskRead, outColor: Palette.diskWrite, floor: 2_000_000)
        }
    }

    /// "CPU 104° · GPU 126°", or the hottest sensor on Macs where the two can't be told apart.
    private func chipDetail(_ s: SensorReading?, _ unit: TemperatureUnit) -> String {
        if let cpu = s?.cpuTemp, let gpu = s?.gpuTemp {
            return "CPU \(unit.format(cpu, unit: false)) · GPU \(unit.format(gpu, unit: false))"
        }
        return s?.hottest.map { "hottest \(unit.format($0, unit: false))" } ?? "unavailable"
    }

    private var sensorsCard: some View {
        let s = model.sensors
        let unit = model.temperatureUnit
        let degrees: (Double?) -> String = { $0.map { unit.format($0) } ?? "–" }
        // 20°C reads as empty and 100°C as full.
        let heat: (Double?) -> Double? = { $0.map { max(0, min(1, ($0 - 20) / 80)) } }
        let fans = s?.fans ?? []
        let avgRpm = fans.isEmpty ? nil : fans.map(\.rpm).reduce(0, +) / Double(fans.count)
        let fanLevel = fans.isEmpty ? nil : fans.map(\.level).max()

        return Card(title: "Sensors", trailing: "experimental") {
            HStack(spacing: 8) {
                SensorTile(symbol: "cpu", title: "Chip", value: degrees(s?.chip),
                           detail: chipDetail(s, unit), level: heat(s?.chip), colors: Palette.temperature)
                SensorTile(symbol: "internaldrive", title: "SSD", value: degrees(s?.ssd),
                           detail: s?.ssd == nil ? "unavailable" : "internal storage",
                           level: heat(s?.ssd), colors: Palette.temperature)
                SensorTile(symbol: "fan", title: "Fans",
                           value: avgRpm.map { "\(Int($0.rounded())) rpm" } ?? "–",
                           detail: fans.isEmpty ? "no fans found"
                               : "\(fans.count) fan\(fans.count == 1 ? "" : "s") · \(Int((fanLevel ?? 0) * 100))% of max",
                           level: fanLevel, colors: Palette.cpu)
                SensorTile(symbol: "bolt.fill", title: "GPU power",
                           value: s?.gpuWatts.map { String(format: "%.1f W", $0) } ?? "–",
                           detail: s?.gpuWatts == nil ? "measuring…" : "graphics cores",
                           level: s?.gpuWatts.map { min(1, $0 / 60) }, colors: Palette.gpu)
            }
        }
    }

    // MARK: - Footer

    /// The chip's temperature in words, e.g. "Warm · 131°F". macOS's own thermal state only
    /// changes once the Mac starts slowing itself down, so it decides the label only then,
    /// or when the Sensors card is off.
    private var thermalChip: Chip {
        if model.thermal == .serious || model.thermal == .critical {
            return Chip(symbol: "flame.fill", text: "Throttling", color: Palette.hot)
        }
        if let celsius = model.sensors?.chip {
            let reading = " · " + model.temperatureUnit.format(celsius)
            switch celsius {
            case ..<50: return Chip(symbol: "thermometer.low", text: "Cool" + reading, color: Palette.calm)
            case ..<70: return Chip(symbol: "thermometer.medium", text: "Warm" + reading, color: Palette.warm)
            case ..<90: return Chip(symbol: "thermometer.high", text: "Hot" + reading, color: Palette.mem[1])
            default: return Chip(symbol: "flame.fill", text: "Very hot" + reading, color: Palette.hot)
            }
        }
        return model.thermal == .fair
            ? Chip(symbol: "thermometer.medium", text: "Warm", color: Palette.warm)
            : Chip(symbol: "thermometer.medium", text: "Normal", color: Palette.calm)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            thermalChip
            Spacer()
            IconButton(symbol: "waveform.path.ecg", help: "Open Activity Monitor") {
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"),
                    configuration: .init())
            }
            IconButton(symbol: "slider.horizontal.3", help: "Settings", action: toggleSettings)
            IconButton(symbol: "power", help: "Quit MetricBar") { NSApp.terminate(nil) }
        }
    }
}

// MARK: - Settings

struct SettingsSheet: View {
    @ObservedObject var model: Monitor
    var done: () -> Void

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @Namespace private var segment

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Settings").font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Button(action: done) {
                    Text("Done")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(LinearGradient(colors: Palette.cpu, startPoint: .leading, endPoint: .trailing)))
                        .foregroundStyle(Palette.inkBottom)
                }
                .buttonStyle(.plain)
            }

            section("Menu bar") {
                HStack(spacing: 8) {
                    ForEach(BarStyle.allCases) { styleTile($0) }
                }
                HStack(spacing: 6) {
                    ForEach(MetricKind.allCases) { metricChip($0) }
                }
            }

            section("General") {
                VStack(spacing: 0) {
                    row("Refresh every") {
                        segmented(Monitor.intervals, selected: model.interval, id: "interval",
                                  label: { "\(Int($0)) sec" }) { model.interval = $0 }
                            .frame(width: 186)
                    }
                    rowDivider
                    row("Temperature") {
                        segmented(TemperatureUnit.allCases, selected: model.temperatureUnit, id: "unit",
                                  label: \.symbol) { model.temperatureUnit = $0 }
                            .frame(width: 112)
                    }
                    rowDivider
                    row("Sensors card") {
                        GlowSwitch(isOn: model.showSensors) { model.showSensors.toggle() }
                    }
                    rowDivider
                    row("Animate updates", detail: "Off uses less CPU while this panel is open") {
                        GlowSwitch(isOn: model.animateUpdates) { model.animateUpdates.toggle() }
                    }
                    rowDivider
                    row("Launch at login", detail: loginError, warning: true) {
                        GlowSwitch(isOn: launchAtLogin) { setLaunchAtLogin(!launchAtLogin) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.07)))
            }

            section("About") { about }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.sheet))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            content()
        }
    }

    /// A list row: name (and an optional hint) on the left, its control on the right.
    private func row<C: View>(_ title: String, detail: String? = nil, warning: Bool = false,
                              @ViewBuilder control: () -> C) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                if let detail {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(warning ? AnyShapeStyle(Palette.warm) : AnyShapeStyle(.tertiary))
                }
            }
            Spacer(minLength: 0)
            control()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 42)
    }

    private static let repoURL = URL(string: "https://github.com/orca44/metricbar")!
    private static let licenseURL = URL(string: "https://github.com/orca44/metricbar/blob/main/LICENSE")!

    private var about: some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("MetricBar \(version)").font(.system(size: 12.5, weight: .medium))
                Text("Free and open source · MIT License · © 2026 Kunal")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            linkButton("GitHub", url: Self.repoURL)
            linkButton("License", url: Self.licenseURL)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.07)))
    }

    /// A small capsule button that opens `url` in the default browser.
    private func linkButton(_ title: String, url: URL) -> some View {
        Button { NSWorkspace.shared.open(url) } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.cpu[0])
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.white.opacity(0.06)))
                .overlay(Capsule().strokeBorder(Palette.cpu[0].opacity(0.35)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
    }

    private var rowDivider: some View {
        Rectangle().fill(.white.opacity(0.06)).frame(height: 1).padding(.leading, 12)
    }

    private func styleTile(_ style: BarStyle) -> some View {
        let selected = model.barStyle == style
        let preview = StatusRenderer.image(style: style, blocks: model.previewBlocks())
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { model.barStyle = style }
        } label: {
            VStack(spacing: 7) {
                Image(nsImage: preview)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 20)
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.35)))
                Text(style.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(selected ? 0.08 : 0.03)))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected
                                  ? AnyShapeStyle(LinearGradient(colors: Palette.heat, startPoint: .leading, endPoint: .trailing))
                                  : AnyShapeStyle(.white.opacity(0.07)),
                                  lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(style.blurb)
    }

    private func metricChip(_ kind: MetricKind) -> some View {
        let selected = model.menuMetrics.contains(kind)
        let colors: [Color] = switch kind {
        case .cpu: Palette.cpu
        case .gpu: Palette.gpu
        case .mem: Palette.mem
        case .net: [Palette.netDown, Palette.netUp]
        }
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.toggleMenuMetric(kind) }
        } label: {
            Text(kind.short)
                .font(.system(size: 10.5, weight: .heavy))
                .tracking(0.8)
                .foregroundStyle(selected ? Palette.inkBottom : colors[0])
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected
                                           ? AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                                           : AnyShapeStyle(.white.opacity(0.06))))
                .overlay(Capsule().strokeBorder(colors[0].opacity(selected ? 0 : 0.35)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(selected && model.menuMetrics.count == 1 ? "At least one metric stays in the menu bar" : "")
    }

    /// A capsule segmented control whose highlight slides between options.
    private func segmented<T: Hashable>(_ options: [T], selected: T, id: String, label: @escaping (T) -> String,
                                        select: @escaping (T) -> Void) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selected
                Text(label(option))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? Palette.inkBottom : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(LinearGradient(colors: Palette.cpu, startPoint: .leading, endPoint: .trailing))
                                .matchedGeometryEffect(id: id, in: segment)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { select(option) }
                    }
            }
        }
        .padding(3)
        .background(Capsule().fill(.white.opacity(0.06)))
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change this. Move MetricBar to Applications first."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Capsule switch with a gradient track and glowing knob.
struct GlowSwitch: View {
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: { withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { action() } }) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? AnyShapeStyle(LinearGradient(colors: Palette.cpu, startPoint: .leading, endPoint: .trailing))
                               : AnyShapeStyle(.white.opacity(0.12)))
                    .shadow(color: isOn ? Palette.cpu[0].opacity(0.5) : .clear, radius: 6)
                Circle()
                    .fill(.white)
                    .padding(2.5)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
            .frame(width: 40, height: 23)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Entrance animation

private struct Entrance: ViewModifier {
    var index: Int
    var shown: Bool
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .animation(.spring(response: 0.55, dampingFraction: 0.82).delay(Double(index) * 0.045), value: shown)
    }
}

extension View {
    func entrance(_ index: Int, _ shown: Bool) -> some View {
        modifier(Entrance(index: index, shown: shown))
    }
}

/// Activity Monitor style: 100% is one full core. "0.4%", "12%", "340%".
func cpuText(_ cores: Double) -> String {
    let pct = cores * 100
    return pct < 9.95 ? String(format: "%.1f%%", pct) : "\(Int(pct.rounded()))%"
}

/// "640 MB", "3.2 GB".
func memoryText(_ bytes: UInt64) -> String {
    let mb = Double(bytes) / 1_048_576
    return mb < 1000 ? "\(Int(mb.rounded())) MB" : String(format: "%.1f GB", mb / 1024)
}
