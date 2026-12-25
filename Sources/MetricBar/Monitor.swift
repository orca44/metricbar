import CSensors
import Foundation
import SwiftUI
import SystemConfiguration

enum BarStyle: String, CaseIterable, Identifiable {
    case pulse, rings, classic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pulse: "Pulse"
        case .rings: "Rings"
        case .classic: "Classic"
        }
    }
    var blurb: String {
        switch self {
        case .pulse: "Live sparklines"
        case .rings: "Mini gauges"
        case .classic: "Plain numbers"
        }
    }
}

/// Metrics that can appear in the menu bar.
enum MetricKind: String, CaseIterable, Identifiable {
    case cpu, gpu, mem, net
    var id: String { rawValue }
    var short: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .mem: "MEM"
        case .net: "NET"
        }
    }
}

enum MemoryPressure: Int32 {
    case normal = 1, warning = 2, critical = 4
    var title: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Elevated"
        case .critical: "Critical"
        }
    }
}

struct GPUUsage {
    var utilization: Double = 0  // 0...1
    var memoryInUse: UInt64 = 0
}

/// Bytes per second in each direction (download/upload, or read/write).
struct Rates: Equatable {
    var inbound: Double = 0
    var outbound: Double = 0
}

struct Fan {
    var rpm: Double
    var minRpm: Double
    var maxRpm: Double
    /// 0 at the fan's idle speed, 1 at its maximum.
    var level: Double { maxRpm > minRpm ? max(0, min(1, (rpm - minRpm) / (maxRpm - minRpm))) : 0 }
}

struct SensorReading {
    var cpuTemp: Double?  // °C, average of the CPU die sensors
    var gpuTemp: Double?  // °C, average of the GPU die sensors
    var hottest: Double?  // °C, hottest single die sensor
    var ssd: Double?
    var fans: [Fan] = []
    var gpuWatts: Double?

    /// The hotter of the CPU and GPU: what the Chip tile and the footer show.
    var chip: Double? { [cpuTemp, gpuTemp].compactMap { $0 }.max() }
}

/// Turns cumulative byte counters into per-second rates.
private struct CounterRate {
    private var last: (a: UInt64, b: UInt64, t: TimeInterval)?

    mutating func update(_ a: UInt64, _ b: UInt64) -> Rates {
        let now = ProcessInfo.processInfo.systemUptime
        defer { last = (a, b, now) }
        guard let last, now > last.t else { return Rates() }
        let dt = now - last.t
        // A counter that went backwards (interface reset, drive ejected) counts as zero.
        return Rates(inbound: a >= last.a ? Double(a - last.a) / dt : 0,
                     outbound: b >= last.b ? Double(b - last.b) / dt : 0)
    }
}

/// Samples the system on a timer and publishes everything the UI shows.
enum TemperatureUnit: String, CaseIterable, Identifiable {
    case fahrenheit, celsius
    var id: Self { self }
    var symbol: String { self == .fahrenheit ? "°F" : "°C" }

    /// Converts a Celsius reading and formats it, e.g. "77°F".
    func format(_ celsius: Double, unit showUnit: Bool = true) -> String {
        let value = self == .fahrenheit ? celsius * 9 / 5 + 32 : celsius
        return "\(Int(value.rounded()))" + (showUnit ? symbol : "°")
    }
}

@MainActor
final class Monitor: ObservableObject {
    static let capacity = 60
    static let intervals: [TimeInterval] = [1, 2, 5]

    @Published private(set) var cpu = CPUUsage(user: 0, system: 0, idle: 1)
    @Published private(set) var memory = MemoryUsage(
        total: ProcessInfo.processInfo.physicalMemory, app: 0, wired: 0, compressed: 0, cached: 0, swapUsed: 0)
    @Published private(set) var gpu = GPUUsage()
    @Published private(set) var net = Rates()
    @Published private(set) var disk = Rates()
    @Published private(set) var cores: [Double] = []
    @Published private(set) var pressure: MemoryPressure = .normal
    @Published private(set) var thermal: ProcessInfo.ThermalState = .nominal
    @Published private(set) var sensors: SensorReading?
    @Published private(set) var apps: [AppUsage] = []

    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var memHistory: [Double] = []
    @Published private(set) var netDownHistory: [Double] = []
    @Published private(set) var netUpHistory: [Double] = []
    @Published private(set) var diskReadHistory: [Double] = []
    @Published private(set) var diskWriteHistory: [Double] = []

    @Published var interval: TimeInterval {
        didSet {
            UserDefaults.standard.set(interval, forKey: "interval")
            if oldValue != interval { restartTimer() }
        }
    }
    @Published var barStyle: BarStyle {
        didSet {
            UserDefaults.standard.set(barStyle.rawValue, forKey: "barStyle")
            onUpdate?()
        }
    }
    @Published private(set) var menuMetrics: Set<MetricKind> {
        didSet {
            UserDefaults.standard.set(menuMetrics.map(\.rawValue).sorted().joined(separator: ","), forKey: "menuMetrics")
            onUpdate?()
        }
    }
    @Published var temperatureUnit: TemperatureUnit {
        didSet { UserDefaults.standard.set(temperatureUnit.rawValue, forKey: "temperatureUnit") }
    }
    @Published var appSort: AppSort {
        didSet { UserDefaults.standard.set(appSort.rawValue, forKey: "appSort") }
    }
    @Published var animateUpdates: Bool {
        didSet { UserDefaults.standard.set(animateUpdates, forKey: "animateUpdates") }
    }
    @Published var showSensors: Bool {
        didSet {
            UserDefaults.standard.set(showSensors, forKey: "showSensors")
            if showSensors { readSensors() } else { sensors = nil }
        }
    }

    /// Called after every sample and whenever the menu bar content changes.
    var onUpdate: (() -> Void)?

    var machineName = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "This Mac"
    let coreClusters = SystemStats.coreClusters()

    private let stats = SystemStats()
    private let processes = ProcessStats()
    private var netCounter = CounterRate()
    private var diskCounter = CounterRate()
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        let savedInterval = defaults.double(forKey: "interval")
        interval = Monitor.intervals.contains(savedInterval) ? savedInterval : 2
        barStyle = BarStyle(rawValue: defaults.string(forKey: "barStyle") ?? "") ?? .pulse
        let savedMetrics = (defaults.string(forKey: "menuMetrics") ?? "")
            .split(separator: ",").compactMap { MetricKind(rawValue: String($0)) }
        menuMetrics = savedMetrics.isEmpty ? [.cpu, .gpu, .mem] : Set(savedMetrics)
        showSensors = defaults.object(forKey: "showSensors") as? Bool ?? true
        animateUpdates = defaults.object(forKey: "animateUpdates") as? Bool ?? true
        temperatureUnit = TemperatureUnit(rawValue: defaults.string(forKey: "temperatureUnit") ?? "") ?? .fahrenheit
        appSort = AppSort(rawValue: defaults.string(forKey: "appSort") ?? "") ?? .cpu
    }

    func start() {
        sample()  // first reading is the average since boot
        restartTimer()
    }

    func toggleMenuMetric(_ kind: MetricKind) {
        if menuMetrics.contains(kind) {
            if menuMetrics.count > 1 { menuMetrics.remove(kind) }  // keep at least one
        } else {
            menuMetrics.insert(kind)
        }
    }

    func sample() {
        if let c = stats.cpu() { cpu = c }
        if let m = stats.memory() { memory = m }
        cores = stats.coreLoads()
        pressure = MemoryPressure(rawValue: stats.memoryPressure()) ?? .normal
        thermal = ProcessInfo.processInfo.thermalState

        var util = 0.0
        var gpuMemory: UInt64 = 0
        if mb_gpu_stats(&util, &gpuMemory) == 0 {
            gpu = GPUUsage(utilization: util / 100, memoryInUse: gpuMemory)
        }
        var a: UInt64 = 0, b: UInt64 = 0
        if mb_net_bytes(&a, &b) == 0 { net = netCounter.update(a, b) }
        if mb_disk_bytes(&a, &b) == 0 { disk = diskCounter.update(a, b) }
        if showSensors { readSensors() }
        apps = processes.sample()

        Monitor.push(&cpuHistory, cpu.total)
        Monitor.push(&gpuHistory, gpu.utilization)
        Monitor.push(&memHistory, memory.fraction)
        Monitor.push(&netDownHistory, net.inbound)
        Monitor.push(&netUpHistory, net.outbound)
        Monitor.push(&diskReadHistory, disk.inbound)
        Monitor.push(&diskWriteHistory, disk.outbound)
        onUpdate?()
    }

    private func readSensors() {
        let temps = mb_read_temps()
        var raw = [mb_fan](repeating: mb_fan(), count: 8)
        let fanCount = Int(mb_read_fans(&raw, Int32(raw.count)))
        let watts = mb_gpu_watts()
        let valid: (Double) -> Double? = { $0.isNaN ? nil : $0 }
        sensors = SensorReading(
            cpuTemp: valid(temps.cpu),
            gpuTemp: valid(temps.gpu),
            hottest: valid(temps.hottest),
            ssd: valid(temps.ssd),
            fans: raw.prefix(max(0, fanCount)).filter { !$0.rpm.isNaN }
                .map { Fan(rpm: $0.rpm, minRpm: $0.minRpm.isNaN ? 0 : $0.minRpm, maxRpm: $0.maxRpm.isNaN ? 0 : $0.maxRpm) },
            gpuWatts: valid(watts))
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static func push(_ history: inout [Double], _ value: Double) {
        history.append(value)
        if history.count > capacity { history.removeFirst(history.count - capacity) }
    }

    // MARK: - Derived text

    var uptimeText: String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    /// The five busiest apps by the chosen measure.
    var topApps: [AppUsage] {
        let sorted = switch appSort {
        case .cpu: apps.sorted { ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }
        case .memory: apps.sorted { $0.memory > $1.memory }
        }
        return Array(sorted.prefix(5))
    }

    /// Fills the history with synthetic curves. Only used by `--render` previews.
    func fillPreviewHistory() {
        let n = Monitor.capacity
        let wave: (Double, Double, Double) -> [Double] = { base, amp, period in
            (0..<n).map { (i: Int) -> Double in
                let t = Double(i)
                let swing: Double = amp * sin(t / period)
                let spike: Double = 0.22 * exp(-pow((t - 38) / 4, 2))
                return max(0.02, min(0.95, base + swing + spike))
            }
        }
        cpuHistory = wave(0.18, 0.12, 5)
        gpuHistory = wave(0.25, 0.10, 7)
        memHistory = (0..<n).map { (i: Int) -> Double in memory.fraction - 0.03 + 0.03 * Double(i) / Double(n) }
        let bursts: (Double, Double) -> [Double] = { scale, seed in
            (0..<n).map { (i: Int) -> Double in
                let t = Double(i) + seed
                let s: Double = max(0, sin(t / 3)) * max(0, sin(t / 11))
                return scale * (0.05 + s * s)
            }
        }
        netDownHistory = bursts(4_000_000, 0)
        netUpHistory = bursts(600_000, 5)
        diskReadHistory = bursts(90_000_000, 9)
        diskWriteHistory = bursts(25_000_000, 2)
        if sensors == nil { readSensors() }
        gpu.utilization = gpuHistory.last ?? 0
        net = Rates(inbound: netDownHistory.last ?? 0, outbound: netUpHistory.last ?? 0)
        disk = Rates(inbound: diskReadHistory.last ?? 0, outbound: diskWriteHistory.last ?? 0)
        // Built-in apps stand in for the owner's real ones, so shared screenshots don't show them.
        let samples: [(String, Double, UInt64)] = [
            ("/Applications/Safari.app", 0.42, 2_100_000_000),
            ("/System/Applications/Music.app", 0.18, 640_000_000),
            ("/System/Applications/Photos.app", 0.12, 1_300_000_000),
            ("/System/Applications/Mail.app", 0.06, 420_000_000),
            ("/System/Applications/Notes.app", 0.03, 260_000_000),
        ]
        apps = samples.map { path, cpu, memory in
            AppUsage(id: path, name: FileManager.default.displayName(atPath: path), bundlePath: path,
                     isSystem: false, cpu: cpu, memory: memory)
        }
    }
}
