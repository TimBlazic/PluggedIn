// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CompanionFeature",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "CompanionFeature", targets: ["CompanionFeature"])
    ],
    dependencies: [
        .package(path: "../PluggedInCore"),
        .package(path: "../DesignSystem"),
    ],
    targets: [
        .target(name: "CompanionFeature", dependencies: ["PluggedInCore", "DesignSystem"]),
        .testTarget(name: "CompanionFeatureTests", dependencies: ["CompanionFeature"]),
    ]
)
