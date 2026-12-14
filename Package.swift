// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ClaudeIsland",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Auto-updates (EdDSA-signed appcast). Only public release builds turn the updater on.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // Pure logic: hook parsing, session state machine, progress, estimates, ghost expiry,
        // hook installer, update policy, onboarding. No AppKit so it can be unit tested headless.
        .target(name: "IslandCore", path: "Sources/IslandCore"),
        // The notch app itself (AppKit + SwiftUI).
        .executableTarget(
            name: "ClaudeIsland",
            dependencies: ["IslandCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/ClaudeIsland",
            // Sparkle.framework is embedded in Contents/Frameworks by scripts/build-app.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "IslandCoreTests",
            dependencies: ["IslandCore"],
            path: "Tests/IslandCoreTests",
            // Spool files written by Task Autopilot, read by path in TaskAutopilotLinkTests.
            exclude: ["Fixtures"]
        ),
    ]
)
