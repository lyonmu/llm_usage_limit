// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenCodeUsage",
    platforms: [.macOS(.v12)],
    products: [.library(name: "UsageCore", targets: ["UsageCore"])],
    targets: [
        .target(name: "UsageCore"),
        .testTarget(
            name: "UsageCoreTests",
            dependencies: ["UsageCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
