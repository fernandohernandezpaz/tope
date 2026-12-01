// swift-tools-version:6.0
// The `tope` package: a battery charge limiter for Apple Silicon MacBooks.

import PackageDescription

let package = Package(
    name: "tope",
    platforms: [.macOS(.v15)],
    targets: [
        // C declaration of the AppleSMC interface struct, so its memory layout
        // is exact (see `smc.h`).
        .target(name: "CSMC"),
        // All the logic, with dependencies injected through protocols so it can
        // be tested without touching the hardware.
        .target(
            name: "TopeCore",
            dependencies: ["CSMC"]
        ),
        // Only parses arguments and wires up the real implementations.
        .executableTarget(
            name: "tope",
            dependencies: ["TopeCore"]
        ),
        .testTarget(
            name: "TopeCoreTests",
            dependencies: ["TopeCore"]
        ),
    ]
)
