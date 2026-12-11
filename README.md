# MetricBar

A menu bar system monitor (CPU, GPU, memory, network, disk and sensors) with an "aurora" dark panel.

**Menu bar**: choose which metrics appear (CPU, GPU, memory, network) and one of three styles in Settings:
- *Pulse*: a live sparkline plus the percentage for each metric
- *Rings*: mini gauges
- *Classic*: plain colored labels and numbers

CPU is cyan, GPU is green, memory is pink, and network shows download and upload speeds. The colors deepen on a light menu bar so they stay readable.

**Click the item** to open the panel:
- A status line ("All calm", "Working hard", "Memory is tight"…), your Mac's name and its uptime
- Ring gauges for CPU (user/system split), GPU (memory in use and power) and memory (used of total)
- Top Apps: the five apps using the most CPU or memory (switch with the CPU / MEM toggle). Helper processes count toward their app, so Safari's web pages count as Safari. Processes owned by root, such as WindowServer and kernel_task, can't be read without admin rights and aren't listed
- Network (download/upload) and disk (read/write) speeds as mirrored charts: upload and write above the line, download and read below
- One bar per CPU core, labeled with your chip's own core names
- Memory broken into App, Wired, Compressed, Cached, Free and Swap, plus memory pressure
- A Sensors card (experimental): chip and SSD temperatures, fan speed and GPU power
- A thermal state chip, and buttons for Activity Monitor, Settings and Quit
- Settings › General: refresh interval, °F or °C, the Sensors card, Animate updates, and Launch at Login. With Animate updates off, new values jump into place instead of animating, and the open panel uses about 2% of a CPU core instead of about 20%

Right-click the item for a quick Quit. Press Esc or click anywhere else to close the panel.

"Memory used" matches Activity Monitor: app + wired + compressed.

## Experimental sensors

Temperatures, fans and GPU power come from private Apple interfaces (HID temperature sensors, the SMC and IOReport), called from `Sources/CSensors`. They work without admin rights, but a macOS update can break them. Turn the card off in Settings to stop reading them.

These can't be read without admin rights, so MetricBar doesn't show them:
- CPU power: the counters read zero, even under full load (tested on an M5 Max)
- Memory bandwidth: the memory controller counters refuse a normal user

## Build

    ./build.sh                 # produces build/MetricBar.app
    open build/MetricBar.app

Move `MetricBar.app` to `/Applications` before turning on Launch at Login.

The app icon is drawn in code by `Scripts/make-icon.swift`. To change it, edit the script and run `swift Scripts/make-icon.swift` to rewrite `Resources/AppIcon.icns`.

Developer flags:
- `MetricBar --once` prints one reading.
- `MetricBar --render <folder>` writes PNG previews of the panel and each menu bar style. The network and disk history in these previews is made up.
