import AppKit

// `MetricBar --once` prints one reading to the terminal and exits.
if CommandLine.arguments.contains("--once") {
    let stats = SystemStats()
    _ = stats.cpu()
    Thread.sleep(forTimeInterval: 1)
    if let cpu = stats.cpu(), let mem = stats.memory() {
        let gb = { (n: UInt64) in String(format: "%.2f GB", Double(n) / 1_073_741_824) }
        print(String(format: "CPU %.1f%% (user %.1f%%, system %.1f%%)", cpu.total * 100, cpu.user * 100, cpu.system * 100))
        print("MEM \(gb(mem.used)) / \(gb(mem.total)) (\(String(format: "%.1f", mem.fraction * 100))%)")
        print("  app \(gb(mem.app)), wired \(gb(mem.wired)), compressed \(gb(mem.compressed)), cached \(gb(mem.cached)), swap \(gb(mem.swapUsed))")
    }
    exit(0)
}

// `MetricBar --render <folder>` writes PNG previews of the UI and exits.
if let i = CommandLine.arguments.firstIndex(of: "--render"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    MainActor.assumeIsolated { PreviewRenderer.render(to: dir) }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
    app.run()
}
