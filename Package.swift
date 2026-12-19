// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Pulse",
    platforms: [.macOS(.v14)],
    targets: [
        // Low-level readers (IOHID temperatures, SMC, IOReport energy, network, processes).
        .target(
            name: "CPulse",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedLibrary("IOReport"),
            ]
        ),
        // Samplers, models and formatting. No UI, unit-tested.
        .target(
            name: "PulseCore",
            dependencies: ["CPulse"],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        // The menu bar app.
        .executableTarget(
            name: "Pulse",
            dependencies: ["PulseCore"]
        ),
        .testTarget(
            name: "PulseCoreTests",
            dependencies: ["PulseCore"]
        ),
    ]
)
