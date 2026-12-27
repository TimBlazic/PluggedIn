// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScreenFeature",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "ScreenFeature", targets: ["ScreenFeature"])
    ],
    dependencies: [
        .package(path: "../DesignSystem"),
        .package(path: "../PluggedInCore"),
    ],
    targets: [
        .target(name: "ScreenFeature", dependencies: ["DesignSystem", "PluggedInCore"]),
        .testTarget(name: "ScreenFeatureTests", dependencies: ["ScreenFeature"]),
    ]
)
