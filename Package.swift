// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lookout",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Lookout", targets: ["Lookout"]),
        .executable(name: "LookoutBar", targets: ["LookoutBar"]),
        .executable(name: "LookoutScroll", targets: ["LookoutScroll"]),
        .executable(name: "LookoutNotch", targets: ["LookoutNotch"])
    ],
    dependencies: [
        // Terminal emulator for the notch panel (MIT). Only the Notch helper links it.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0")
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
        // Checks for a new release, verifies it and swaps the installed apps. Only the
        // dashboard links it, so the helpers never load it.
        .target(
            name: "LookoutUpdate",
            path: "Sources/LookoutUpdate"
        ),
        // The dashboard and settings window (SwiftUI). Runs only while its window is open.
        .executableTarget(
            name: "Lookout",
            dependencies: ["LookoutCore", "LookoutKit", "LookoutUpdate"],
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
        // Notch helper: a terminal and feature icons that grow out of the notch.
        .executableTarget(
            name: "LookoutNotch",
            dependencies: ["LookoutCore", "LookoutKit", .product(name: "SwiftTerm", package: "SwiftTerm")],
            path: "Sources/LookoutNotch"
        ),
        .testTarget(
            name: "LookoutKitTests",
            dependencies: ["LookoutKit"],
            path: "Tests/LookoutKitTests"
        ),
        .testTarget(
            name: "LookoutCoreTests",
            dependencies: ["LookoutCore"],
            path: "Tests/LookoutCoreTests"
        ),
        .testTarget(
            name: "LookoutUpdateTests",
            dependencies: ["LookoutUpdate"],
            path: "Tests/LookoutUpdateTests"
        )
    ]
)
