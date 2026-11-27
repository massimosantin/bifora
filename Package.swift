// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Bifora",
    platforms: [.macOS(.v14)],
    targets: [
        // File system model and operations: no UI, covered by tests.
        .target(name: "BiforaCore"),
        // AppKit application.
        .executableTarget(name: "Bifora", dependencies: ["BiforaCore"]),
        .testTarget(name: "BiforaCoreTests", dependencies: ["BiforaCore"]),
    ]
)
