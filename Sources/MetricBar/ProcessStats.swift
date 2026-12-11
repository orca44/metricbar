import AppKit
import Darwin

/// One app (with all its helper processes) or one stand-alone process.
struct AppUsage: Identifiable, Equatable {
    let id: String  // bundle path, or "proc:" + name
    let name: String
    let bundlePath: String?
    let isSystem: Bool
    var cpu: Double = 0  // 1.0 = one core fully busy, like Activity Monitor's 100%
    var memory: UInt64 = 0  // physical footprint, bytes
}

enum AppSort: String, CaseIterable, Identifiable {
    case cpu, memory
    var id: Self { self }
    var short: String { self == .cpu ? "CPU" : "MEM" }
}

/// Samples every process the user can see and adds them up per app.
/// Processes owned by root (WindowServer, kernel_task, most daemons) can't be read without
/// privileges, so they're left out.
final class ProcessStats {
    private struct Owner {
        let start: UInt64  // process start time, to notice a reused pid
        let app: AppUsage
    }

    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    /// Private but long-standing libSystem call: the app a helper or XPC service works for.
    private let responsibleFor: ResponsibleFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: ResponsibleFn.self) }

    private var owners: [pid_t: Owner] = [:]
    private var lastCPU: [pid_t: UInt64] = [:]
    private var lastTime: UInt64 = 0

    func sample() -> [AppUsage] {
        let now = mach_absolute_time()
        let wall = Double(now - lastTime)
        let first = lastTime == 0
        lastTime = now

        var groups: [String: AppUsage] = [:]
        var seenCPU: [pid_t: UInt64] = [:]
        var seenOwners: [pid_t: Owner] = [:]
        for pid in Self.allPids() {
            guard let ri = Self.usage(pid) else { continue }
            let owner = owners[pid].flatMap { $0.start == ri.ri_proc_start_abstime ? $0 : nil }
                ?? Owner(start: ri.ri_proc_start_abstime, app: describe(pid))
            seenOwners[pid] = owner

            // CPU times are in Mach ticks, the same unit as mach_absolute_time.
            let cpuTicks = ri.ri_user_time + ri.ri_system_time
            seenCPU[pid] = cpuTicks
            var group = groups[owner.app.id] ?? owner.app
            if !first, let before = lastCPU[pid], cpuTicks >= before, wall > 0 {
                group.cpu += Double(cpuTicks - before) / wall
            }
            group.memory += ri.ri_phys_footprint
            groups[owner.app.id] = group
        }
        owners = seenOwners
        lastCPU = seenCPU
        return Array(groups.values)
    }

    // MARK: - Naming

    private func describe(_ pid: pid_t) -> AppUsage {
        let path = Self.path(pid)
        if let bundle = Self.outermostApp(path) { return Self.app(bundle) }
        // XPC services and system helpers (Safari's web pages, for one) count toward the app they serve.
        if path.contains(".xpc/") || path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/"),
           let responsible = responsibleFor?(pid), responsible > 0, responsible != pid,
           let bundle = Self.outermostApp(Self.path(responsible)) {
            return Self.app(bundle)
        }
        var name = (path as NSString).lastPathComponent
        if name.isEmpty {
            var buf = [CChar](repeating: 0, count: 64)
            proc_name(pid, &buf, UInt32(buf.count))
            name = String(cString: buf)
        }
        let system = path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/") || path.hasPrefix("/usr/sbin/")
        return AppUsage(id: "proc:" + name, name: name, bundlePath: nil, isSystem: system)
    }

    private static func app(_ bundle: String) -> AppUsage {
        AppUsage(id: bundle, name: FileManager.default.displayName(atPath: bundle),
                 bundlePath: bundle, isSystem: false)
    }

    /// "/Applications/Google Chrome.app/Contents/Frameworks/…Helper.app/…" → "/Applications/Google Chrome.app".
    private static func outermostApp(_ path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    // MARK: - libproc

    private static func allPids() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return Array(pids.prefix(max(0, Int(count)))).filter { $0 > 0 }
    }

    private static func usage(_ pid: pid_t) -> rusage_info_v4? {
        var ri = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &ri) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? ri : nil
    }

    private static func path(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
    }
}

/// App icons, loaded once per bundle.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for bundlePath: String) -> NSImage {
        if let cached = cache[bundlePath] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: bundlePath)
        cache[bundlePath] = icon
        return icon
    }
}
