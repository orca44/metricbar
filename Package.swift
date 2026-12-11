// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MetricBar",
    platforms: [.macOS(.v14)],
    targets: [
        // C shims for IOKit, SMC, IOReport and HID sensor APIs.
        .target(
            name: "CSensors",
            path: "Sources/CSensors",
            linkerSettings: [
                .linkedLibrary("IOReport"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .executableTarget(name: "MetricBar", dependencies: ["CSensors"], path: "Sources/MetricBar"),
    ]
)
