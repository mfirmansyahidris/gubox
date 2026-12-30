// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GuBox",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GuBox", targets: ["GuBox"]),
        .executable(name: "GuBoxBar", targets: ["GuBoxBar"]),
        .executable(name: "GuBoxScroll", targets: ["GuBoxScroll"]),
        .executable(name: "GuBoxNotch", targets: ["GuBoxNotch"]),
        .executable(name: "GuBoxVoice", targets: ["GuBoxVoice"]),
        .executable(name: "GuBoxAndroid", targets: ["GuBoxAndroid"]),
        .executable(name: "GuBoxMCP", targets: ["GuBoxMCP"])
    ],
    dependencies: [
        // Terminal emulator for the notch panel (MIT). Only the Notch helper links it.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0")
    ],
    targets: [
        // Platform-level readers and pure models. No UI, no resources.
        .target(
            name: "GuBoxCore",
            path: "Sources/GuBoxCore"
        ),
        // Shared by every guBOX process: settings, sampling, formatting, colors,
        // localized strings and the menu bar renderer. AppKit only, never SwiftUI.
        .target(
            name: "GuBoxKit",
            dependencies: ["GuBoxCore"],
            path: "Sources/GuBoxKit",
            resources: [.process("Resources")]
        ),
        // Checks for a new release, verifies it and swaps the installed apps. Only the
        // dashboard links it, so the helpers never load it.
        .target(
            name: "GuBoxUpdate",
            path: "Sources/GuBoxUpdate"
        ),
        // Finds files that can go and moves them to the Trash. The dashboard and the MCP server link it.
        .target(
            name: "GuBoxClean",
            path: "Sources/GuBoxClean"
        ),
        // Records what apps connect to, for the Network page. Only the dashboard links it.
        // Its connections run on their own queue or thread, which Swift 6 can't check.
        .target(
            name: "GuBoxNetwork",
            path: "Sources/GuBoxNetwork",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The dashboard and settings window (SwiftUI). Runs only while its window is open.
        .executableTarget(
            name: "GuBox",
            dependencies: ["GuBoxClean", "GuBoxCore", "GuBoxKit", "GuBoxNetwork", "GuBoxUpdate"],
            path: "Sources/GuBox"
        ),
        // Menu bar helper: a small AppKit-only agent that keeps running in the background.
        .executableTarget(
            name: "GuBoxBar",
            dependencies: ["GuBoxCore", "GuBoxKit"],
            path: "Sources/GuBoxBar"
        ),
        // Scroll helper: reverses the scroll direction per device. Needs Accessibility.
        .executableTarget(
            name: "GuBoxScroll",
            dependencies: ["GuBoxKit"],
            path: "Sources/GuBoxScroll"
        ),
        // Notch helper: a terminal and feature icons that grow out of the notch.
        .executableTarget(
            name: "GuBoxNotch",
            dependencies: ["GuBoxCore", "GuBoxKit", .product(name: "SwiftTerm", package: "SwiftTerm")],
            path: "Sources/GuBoxNotch"
        ),
        // Voice helper: lets only the user's voice through to guBOX Mic. Its models and the
        // driver (Sources/GuBoxMic, in C) are added by Scripts/bundle-app.sh.
        .executableTarget(
            name: "GuBoxVoice",
            dependencies: ["GuBoxKit"],
            path: "Sources/GuBoxVoice"
        ),
        // Reads an Android phone over USB and serves its files to Finder as a drive. Only the
        // Android helper links it. It runs on its own queue and threads, which Swift 6 can't check.
        .target(
            name: "GuBoxPhone",
            dependencies: ["GuBoxKit"],
            path: "Sources/GuBoxPhone",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Android helper: shows a connected phone in Finder.
        .executableTarget(
            name: "GuBoxAndroid",
            dependencies: ["GuBoxKit", "GuBoxPhone"],
            path: "Sources/GuBoxAndroid"
        ),
        // What Claude and other agents can use, over MCP. Started by the agent, for as long as
        // its session runs.
        .target(
            name: "GuBoxAgent",
            dependencies: ["GuBoxClean", "GuBoxCore", "GuBoxKit"],
            path: "Sources/GuBoxAgent"
        ),
        .executableTarget(
            name: "GuBoxMCP",
            dependencies: ["GuBoxAgent", "GuBoxKit"],
            path: "Sources/GuBoxMCP"
        ),
        .testTarget(
            name: "GuBoxAgentTests",
            dependencies: ["GuBoxAgent"],
            path: "Tests/GuBoxAgentTests"
        ),
        .testTarget(
            name: "GuBoxKitTests",
            dependencies: ["GuBoxKit"],
            path: "Tests/GuBoxKitTests"
        ),
        .testTarget(
            name: "GuBoxCoreTests",
            dependencies: ["GuBoxCore"],
            path: "Tests/GuBoxCoreTests"
        ),
        .testTarget(
            name: "GuBoxUpdateTests",
            dependencies: ["GuBoxUpdate"],
            path: "Tests/GuBoxUpdateTests"
        ),
        .testTarget(
            name: "GuBoxCleanTests",
            dependencies: ["GuBoxClean"],
            path: "Tests/GuBoxCleanTests"
        ),
        .testTarget(
            name: "GuBoxNotchTests",
            dependencies: ["GuBoxNotch"],
            path: "Tests/GuBoxNotchTests"
        ),
        .testTarget(
            name: "GuBoxVoiceTests",
            dependencies: ["GuBoxVoice"],
            path: "Tests/GuBoxVoiceTests"
        ),
        .testTarget(
            name: "GuBoxNetworkTests",
            dependencies: ["GuBoxNetwork"],
            path: "Tests/GuBoxNetworkTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "GuBoxPhoneTests",
            dependencies: ["GuBoxKit", "GuBoxPhone"],
            path: "Tests/GuBoxPhoneTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
