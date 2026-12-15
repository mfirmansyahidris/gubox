// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lookout",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Lookout", targets: ["Lookout"])
    ],
    targets: [
        // Platform-level readers and pure models. No UI, no resources.
        .target(
            name: "LookoutCore",
            path: "Sources/LookoutCore"
        ),
        // The SwiftUI application: features, design system and localized strings.
        .executableTarget(
            name: "Lookout",
            dependencies: ["LookoutCore"],
            path: "Sources/Lookout",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "LookoutCoreTests",
            dependencies: ["LookoutCore"],
            path: "Tests/LookoutCoreTests"
        )
    ]
)
