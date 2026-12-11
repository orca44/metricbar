import Darwin
import Foundation
import IOKit

/// One tier of CPU cores, e.g. "Super", and the logical CPU numbers that belong to it.
struct CoreCluster {
    let name: String
    let cpus: [Int]
}

struct CPUUsage {
    var user: Double    // 0...1
    var system: Double  // 0...1
    var idle: Double    // 0...1
    var total: Double { user + system }
}

struct MemoryUsage {
    var total: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    var cached: UInt64
    var swapUsed: UInt64

    /// Matches Activity Monitor's "Memory Used": app + wired + compressed.
    var used: UInt64 { app + wired + compressed }
    var fraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

/// Reads CPU and memory figures from the Mach kernel interfaces.
final class SystemStats {
    private let host = mach_host_self()
    private var previousTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private lazy var pageSize: UInt64 = {
        var size: vm_size_t = 0
        host_page_size(host, &size)
        return UInt64(size)
    }()

    /// CPU usage since the previous call. The first call measures since boot.
    func cpu() -> CPUUsage? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let now = (user: UInt64(info.cpu_ticks.0),
                   system: UInt64(info.cpu_ticks.1),
                   idle: UInt64(info.cpu_ticks.2),
                   nice: UInt64(info.cpu_ticks.3))
        let prev = previousTicks ?? (0, 0, 0, 0)
        previousTicks = now

        // Tick counters are 32-bit and can wrap; &- keeps the delta correct.
        let user = Double(UInt32(truncatingIfNeeded: now.user &- prev.user))
            + Double(UInt32(truncatingIfNeeded: now.nice &- prev.nice))
        let system = Double(UInt32(truncatingIfNeeded: now.system &- prev.system))
        let idle = Double(UInt32(truncatingIfNeeded: now.idle &- prev.idle))
        let total = user + system + idle
        guard total > 0 else { return CPUUsage(user: 0, system: 0, idle: 1) }
        return CPUUsage(user: user / total, system: system / total, idle: idle / total)
    }

    func memory() -> MemoryUsage? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let page = pageSize
        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        return MemoryUsage(
            total: ProcessInfo.processInfo.physicalMemory,
            app: (anonymous > purgeable ? anonymous - purgeable : 0) * page,
            wired: UInt64(stats.wire_count) * page,
            compressed: UInt64(stats.compressor_page_count) * page,
            cached: (UInt64(stats.external_page_count) + purgeable) * page,
            swapUsed: swapUsed())
    }

    private var previousCoreTicks: [[UInt32]] = []

    /// Busy fraction (0...1) of each logical core since the previous call.
    func coreLoads() -> [Double] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        var loads: [Double] = []
        var current: [[UInt32]] = []
        for core in 0..<Int(cpuCount) {
            let ticks = (0..<states).map { UInt32(bitPattern: info[core * states + $0]) }
            let prev = core < previousCoreTicks.count ? previousCoreTicks[core] : Array(repeating: 0, count: states)
            let delta = zip(ticks, prev).map { Double($0 &- $1) }
            let busy = delta[Int(CPU_STATE_USER)] + delta[Int(CPU_STATE_SYSTEM)] + delta[Int(CPU_STATE_NICE)]
            let total = busy + delta[Int(CPU_STATE_IDLE)]
            loads.append(total > 0 ? busy / total : 0)
            current.append(ticks)
        }
        previousCoreTicks = current
        return loads
    }

    /// Kernel memory pressure level: 1 normal, 2 warning, 4 critical.
    func memoryPressure() -> Int32 {
        Int32(SystemStats.sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1)
    }

    static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    /// Core tiers as the chip names them, fastest first, e.g. Super (6) then Performance (12).
    static func coreClusters() -> [CoreCluster] {
        let levels: [(name: String, count: Int)] = (0..<(sysctlInt("hw.nperflevels") ?? 0)).compactMap { i in
            guard let name = sysctlString("hw.perflevel\(i).name"),
                  let count = sysctlInt("hw.perflevel\(i).logicalcpu") else { return nil }
            return (name, count)
        }
        guard !levels.isEmpty else { return [] }

        // The device tree says which cluster type each CPU is in. Fastest types first.
        let types = cpuClusterTypes()
        let rank = ["P": 0, "M": 1, "E": 2]
        let groups = Dictionary(grouping: types.keys.sorted(), by: { types[$0]! })
            .map { (type: $0.key, cpus: $0.value) }
            .sorted { (rank[$0.type] ?? 9, $0.cpus[0]) < (rank[$1.type] ?? 9, $1.cpus[0]) }
        if groups.count == levels.count, zip(groups, levels).allSatisfy({ $0.cpus.count == $1.count }) {
            return zip(groups, levels).map { CoreCluster(name: $1.name, cpus: $0.cpus) }
        }

        // Fallback: Apple silicon numbers its CPUs from the slowest cluster up.
        var next = 0
        return levels.reversed().map { level -> CoreCluster in
            defer { next += level.count }
            return CoreCluster(name: level.name, cpus: Array(next..<next + level.count))
        }.reversed()
    }

    /// Logical CPU number → cluster type ("P", "M", "E") from IODeviceTree:/cpus.
    private static func cpuClusterTypes() -> [Int: String] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [:] }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        var result: [Int: String] = [:]
        while case let cpu = IOIteratorNext(iterator), cpu != 0 {
            defer { IOObjectRelease(cpu) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(cpu, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard let id = (property("logical-cpu-id") as? NSNumber)?.intValue,
                  let type = property("cluster-type") as? Data else { continue }
            result[id] = String(decoding: type.prefix { $0 != 0 }, as: UTF8.self)
        }
        return result
    }

    private func swapUsed() -> UInt64 {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else { return 0 }
        return swap.xsu_used
    }
}
