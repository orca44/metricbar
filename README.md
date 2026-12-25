# MetricBar

MetricBar is a free, open-source system monitor for Apple silicon Macs that lives in the menu bar. It shows live CPU, GPU, memory and network use next to the clock. Click it for a panel with the apps using the most CPU or memory, per-core load, disk and network speeds, a memory breakdown, and chip temperatures, fan speed and GPU power.

It is a native Swift and AppKit app with no dependencies. It makes no network connections and collects no data (see [Privacy and security](#privacy-and-security)).

<p align="center"><img src="docs/panel.png" width="560" alt="The MetricBar panel: CPU, GPU and memory rings, per-core load, memory breakdown, top apps, network and disk charts, and sensors"></p>

## Install

There's no prebuilt download yet, so build it from source. You need an Apple silicon Mac with macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

    git clone https://github.com/orca44/metricbar.git
    cd metricbar
    ./build.sh
    mv build/MetricBar.app /Applications/
    open /Applications/MetricBar.app

MetricBar has no Dock icon. Look for it in the menu bar.

## Features

**Menu bar**: choose which metrics appear (CPU, GPU, memory, network) and one of three styles in Settings:
- *Pulse*: a live sparkline plus the percentage for each metric
- *Rings*: mini gauges
- *Classic*: plain colored labels and numbers

<img src="docs/menubar-pulse.png" height="28" alt="Pulse style"><br><img src="docs/menubar-rings.png" height="28" alt="Rings style"><br><img src="docs/menubar-classic.png" height="28" alt="Classic style">

CPU is cyan, GPU is green, memory is pink, and network shows download and upload speeds. The colors deepen on a light menu bar so they stay readable.

**Click the item** to open the panel:
- A status line ("All calm", "Working hard", "Memory is tight"…), your Mac's name and its uptime
- Ring gauges for CPU (user/system split), GPU (memory in use and power) and memory (used of total)
- Top Apps: the five apps using the most CPU or memory (switch with the CPU / MEM toggle). Helper processes count toward their app, so Safari's web pages count as Safari. Processes owned by root, such as WindowServer and kernel_task, can't be read without admin rights and aren't listed
- Network (download/upload) and disk (read/write) speeds as mirrored charts: upload and write above the line, download and read below
- One bar per CPU core, labeled with your chip's own core names
- Memory broken into App, Wired, Compressed, Cached, Free and Swap, plus memory pressure
- A Sensors card (experimental): chip temperature (CPU and GPU), SSD temperature, fan speed and GPU power
- A temperature chip based on whichever is hotter, the CPU or the GPU: Cool under 50 °C (122 °F), Warm to 70 °C (158 °F), Hot to 90 °C (194 °F), then Very hot. It says Throttling when macOS starts slowing the Mac to cool it. With the Sensors card off, it shows macOS's own thermal state instead
- Buttons for Activity Monitor, Settings and Quit
- Settings › General: refresh interval, °F or °C, the Sensors card, Animate updates, and Launch at Login. With Animate updates off, new values jump into place instead of animating, and the open panel uses about 2% of a CPU core instead of about 20%
- Settings › About: the version, the license and links to this repository and its license

Right-click the item for a quick Quit. Press Esc or click anywhere else to close the panel.

"Memory used" matches Activity Monitor: app + wired + compressed.

## Experimental sensors

Temperatures, fans and GPU power come from private Apple interfaces, called from `Sources/CSensors`. Chip temperatures come from the SMC's CPU and GPU die sensors. The SSD, and the chip on Macs whose SMC has no die sensors, come from the HID temperature sensors. Fans come from the SMC and GPU power from IOReport. They work without admin rights, but a macOS update can break them. Turn the card off in Settings to stop reading them.

These can't be read without admin rights, so MetricBar doesn't show them:
- CPU power: the counters read zero, even under full load (tested on an M5 Max)
- Memory bandwidth: the memory controller counters refuse a normal user

## Privacy and security

- MetricBar makes no network connections and collects no data. Your settings stay in the app's own preferences on your Mac.
- Network figures are byte counts per interface. MetricBar never sees what's sent or received.
- Top Apps reads each process's name, path, CPU time and memory, the same figures Activity Monitor shows.
- Fan speeds are read-only: MetricBar never writes to the SMC or changes fan speeds.
- MetricBar needs no admin password, helper tool, Accessibility access or Input Monitoring access. While the panel is open it watches for mouse clicks elsewhere so it can close. It can't see keystrokes.
- Launch at Login stays off until you turn it on.

## Requirements

An Apple silicon Mac with macOS 14 or later. The build is arm64 only.

## Build

    ./build.sh                 # produces build/MetricBar.app
    open build/MetricBar.app

Move `MetricBar.app` to `/Applications` before turning on Launch at Login.

Project layout:
- `Sources/MetricBar`: the app (Swift: menu bar item, panel, settings, process and system stats)
- `Sources/CSensors`: C code for the IOKit, SMC, IOReport and HID sensor reads
- `Scripts/make-icon.swift`: draws the app icon
- `build.sh`: builds, bundles and signs `build/MetricBar.app`

## Distribution

MetricBar isn't on the Mac App Store, for two reasons:
- **The App Sandbox**: every App Store app must run in it, and it blocks reading other processes, the SMC and IOReport. Top Apps, fan speeds and GPU power stop working there. This was tested with a sandboxed build.
- **Private interfaces**: App Review rejects apps that use private interfaces, and the Sensors card relies on them.

To share a build outside the App Store, sign it with a Developer ID certificate and have Apple notarize it. Otherwise Gatekeeper blocks it on other Macs. You need an Apple Developer Program membership.

    SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh
    ditto -c -k --keepParent build/MetricBar.app MetricBar.zip
    xcrun notarytool submit MetricBar.zip --keychain-profile <profile> --wait
    xcrun stapler staple build/MetricBar.app
    ditto -c -k --keepParent build/MetricBar.app MetricBar.zip   # zip again: this copy carries the ticket

`build.sh` always signs with the hardened runtime, which notarization requires. Every feature works with it on.

The app icon is drawn in code by `Scripts/make-icon.swift`. To change it, edit the script and run `swift Scripts/make-icon.swift` to rewrite `Resources/AppIcon.icns`.

Developer flags:
- `MetricBar --once` prints one reading.
- `MetricBar --render <folder>` writes PNG previews of the panel and each menu bar style. The network and disk history and the Top Apps list in these previews are made up, and the Mac is called "My Mac", so the previews are safe to share. The screenshots in `docs/` were made this way.

## Contributing

Bug reports and pull requests are welcome. Please include your Mac model and macOS version, because the sensors differ from chip to chip.

## License

MetricBar is released under the [MIT License](LICENSE). Copyright © 2026 [Kunal](https://github.com/orca44).

All of the code and the app icon are original to this project, and it bundles no third-party code, fonts or images. The panel uses Apple's SF Symbols through the system, as Apple's license allows for apps on its platforms. The app icon doesn't use them.

Apple, Mac, macOS and Apple silicon are trademarks of Apple Inc. MetricBar is an independent project and is not affiliated with or endorsed by Apple.
