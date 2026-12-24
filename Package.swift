// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Ember",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EmberCore"),
        .executableTarget(name: "Ember", dependencies: ["EmberCore"]),
        // Plain executable instead of XCTest so it runs without full Xcode.
        .executableTarget(name: "EmberCheck", dependencies: ["EmberCore"]),
    ],
    swiftLanguageModes: [.v5]
)
