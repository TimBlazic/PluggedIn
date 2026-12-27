// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SSHTransport",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SSHTransport", targets: ["SSHTransport"])
    ],
    dependencies: [
        .package(path: "../PluggedInCore"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.106.1"),
        .package(url: "https://github.com/apple/swift-nio-ssh.git", .upToNextMinor(from: "0.15.5")),
        .package(
            url: "https://github.com/apple/swift-nio-transport-services.git",
            .upToNextMinor(from: "1.28.1")
        ),
    ],
    targets: [
        .target(
            name: "SSHTransport",
            dependencies: [
                "PluggedInCore",
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOFoundationCompat", package: "swift-nio"),
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIOTransportServices", package: "swift-nio-transport-services"),
            ]
        ),
        .testTarget(
            name: "SSHTransportTests",
            dependencies: [
                "SSHTransport",
                .product(name: "NIOEmbedded", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
            ]
        ),
    ]
)
