// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TerminalFeature",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "TerminalFeature", targets: ["TerminalFeature"])
    ],
    dependencies: [
        .package(path: "../DesignSystem"),
        .package(path: "../PluggedInCore"),
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.11.2"),
    ],
    targets: [
        .target(
            name: "TerminalFeature",
            dependencies: [
                "DesignSystem", "PluggedInCore", .product(name: "SwiftTerm", package: "SwiftTerm"),
            ]
        ),
        .testTarget(name: "TerminalFeatureTests", dependencies: ["TerminalFeature"]),
    ]
)
