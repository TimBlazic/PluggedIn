// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PluggedInCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PluggedInCore", targets: ["PluggedInCore"])
    ],
    targets: [
        .target(name: "PluggedInCore"),
        .testTarget(name: "PluggedInCoreTests", dependencies: ["PluggedInCore"]),
    ]
)
