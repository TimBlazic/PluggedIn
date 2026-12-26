// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "RDPEngine",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "RDPEngine", targets: ["RDPEngine"])
    ],
    dependencies: [
        .package(path: "../PluggedInCore")
    ],
    targets: [
        .target(name: "RDPEngine", dependencies: ["PluggedInCore"]),
        .testTarget(name: "RDPEngineTests", dependencies: ["RDPEngine"]),
    ]
)
