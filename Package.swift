// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lookout",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Lookout", targets: ["Lookout"]),
        .executable(name: "LookoutBar", targets: ["LookoutBar"]),
        .executable(name: "LookoutScroll", targets: ["LookoutScroll"])
    ],
    targets: [
        // Platform-level readers and pure models. No UI, no resources.
        .target(
            name: "LookoutCore",
            path: "Sources/LookoutCore"
        ),
        // Shared by every Lookout process: settings, sampling, formatting, colors,
        // localized strings and the menu bar renderer. AppKit only, never SwiftUI.
        .target(
            name: "LookoutKit",
            dependencies: ["LookoutCore"],
            path: "Sources/LookoutKit",
            resources: [.process("Resources")]
        ),
        // The dashboard and settings window (SwiftUI). Runs only while its window is open.
        .executableTarget(
            name: "Lookout",
            dependencies: ["LookoutCore", "LookoutKit"],
            path: "Sources/Lookout"
        ),
        // Menu bar helper: a small AppKit-only agent that keeps running in the background.
        .executableTarget(
            name: "LookoutBar",
            dependencies: ["LookoutCore", "LookoutKit"],
            path: "Sources/LookoutBar"
        ),
        // Scroll helper: reverses the scroll direction per device. Needs Accessibility.
        .executableTarget(
            name: "LookoutScroll",
            dependencies: ["LookoutKit"],
            path: "Sources/LookoutScroll"
        ),
        .testTarget(
            name: "LookoutCoreTests",
            dependencies: ["LookoutCore"],
            path: "Tests/LookoutCoreTests"
        )
    ]
)
