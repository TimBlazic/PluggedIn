// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ManageFeature",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "ManageFeature", targets: ["ManageFeature"])
    ],
    dependencies: [
        .package(path: "../DesignSystem"),
        .package(path: "../PluggedInCore"),
    ],
    targets: [
        .target(name: "ManageFeature", dependencies: ["DesignSystem", "PluggedInCore"]),
        .testTarget(name: "ManageFeatureTests", dependencies: ["ManageFeature"]),
    ]
)
