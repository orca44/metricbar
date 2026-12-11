import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// The "aurora" palette: CPU runs cyan→indigo, memory runs pink→amber.
enum Palette {
    static let cpu = [Color(hex: 0x22D3EE), Color(hex: 0x818CF8)]
    static let mem = [Color(hex: 0xF472B6), Color(hex: 0xFB923C)]
    static let heat = [Color(hex: 0x22D3EE), Color(hex: 0x818CF8), Color(hex: 0xF472B6)]

    static let gpu = [Color(hex: 0x4ADE80), Color(hex: 0xA3E635)]
    static let netDown = Color(hex: 0x38BDF8)
    static let netUp = Color(hex: 0xFBBF24)
    static let diskRead = Color(hex: 0xA78BFA)
    static let diskWrite = Color(hex: 0x2DD4BF)
    /// Core tiers, fastest first: violet→fuchsia, then cyan→sky, then green.
    static let coreTiers = [
        [Color(hex: 0x818CF8), Color(hex: 0xE879F9)],
        [Color(hex: 0x22D3EE), Color(hex: 0x38BDF8)],
        [Color(hex: 0x34D399), Color(hex: 0xA3E635)],
    ]
    static let temperature = [Color(hex: 0x34D399), Color(hex: 0xFBBF24), Color(hex: 0xF43F5E)]

    static let calm = Color(hex: 0x34D399)
    static let busy = Color(hex: 0x818CF8)
    static let warm = Color(hex: 0xFBBF24)
    static let hot = Color(hex: 0xF43F5E)

    static let app = Color(hex: 0xF472B6)
    static let wired = Color(hex: 0xFB923C)
    static let compressed = Color(hex: 0xA78BFA)
    static let cached = Color(hex: 0x64748B)
    static let free = Color.white.opacity(0.08)

    static let inkTop = Color(hex: 0x111629)
    static let inkBottom = Color(hex: 0x070912)
    static let sheet = Color(hex: 0x12172A)
}

/// Menu bar colors. Light menu bars get deeper shades so they stay readable.
enum Swatch {
    static let cpuDark = NSColor(hex: 0x22D3EE)
    static let cpuLight = NSColor(hex: 0x0E7490)
    static let memDark = NSColor(hex: 0xF472B6)
    static let memLight = NSColor(hex: 0xBE185D)
    static let gpuDark = NSColor(hex: 0x4ADE80)
    static let gpuLight = NSColor(hex: 0x15803D)
    static let downDark = NSColor(hex: 0x38BDF8)
    static let downLight = NSColor(hex: 0x0369A1)
    static let upDark = NSColor(hex: 0xFBBF24)
    static let upLight = NSColor(hex: 0xB45309)
}

/// "820 KB/s", "4.1 MB/s", "1.25 GB/s" (decimal units, like Activity Monitor).
func rateText(_ bytesPerSecond: Double) -> String {
    let b = max(0, bytesPerSecond)
    if b < 1e6 { return "\(Int(b / 1e3)) KB/s" }
    if b < 1e9 { return String(format: b < 1e8 ? "%.1f MB/s" : "%.0f MB/s", b / 1e6) }
    return String(format: "%.2f GB/s", b / 1e9)
}

/// Menu bar form, at most 4 characters: "0K", "820K", "4.1M", "120M", "1.2G".
func compactRate(_ bytesPerSecond: Double) -> String {
    let b = max(0, bytesPerSecond)
    if b < 1e6 { return "\(Int(b / 1e3))K" }
    if b < 1e9 { return b < 1e7 ? String(format: "%.1fM", b / 1e6) : "\(Int(b / 1e6))M" }
    return String(format: "%.1fG", b / 1e9)
}

func gigabytes(_ n: UInt64) -> String {
    String(format: "%.1f GB", Double(n) / 1_073_741_824)
}

func percentText(_ fraction: Double) -> String {
    "\(Int((max(0, min(1, fraction)) * 100).rounded()))%"
}
