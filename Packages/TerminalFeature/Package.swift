// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TerminalFeature",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "TerminalFeature", targets: ["TerminalFeature"])
    ],
    dependencies: [
        .package(path: "../PluggedInCore")
    ],
    targets: [
        .target(name: "TerminalFeature", dependencies: ["PluggedInCore"]),
        .testTarget(name: "TerminalFeatureTests", dependencies: ["TerminalFeature"]),
    ]
)
