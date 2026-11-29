// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Bifora",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Automatic updates (MIT licence).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
        // The terminal under the panels (MIT licence).
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.20.0"),
    ],
    targets: [
        // File system model and operations: no UI, covered by tests.
        .target(name: "BiforaCore"),
        // AppKit application.
        .executableTarget(
            name: "Bifora",
            dependencies: ["BiforaCore", .product(name: "Sparkle", package: "Sparkle"), .product(name: "SwiftTerm", package: "SwiftTerm")],
            // Sparkle.framework sits in Contents/Frameworks of the app.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "BiforaCoreTests", dependencies: ["BiforaCore"]),
    ]
)
