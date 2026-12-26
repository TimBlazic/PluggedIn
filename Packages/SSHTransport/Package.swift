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
        .package(url: "https://github.com/apple/swift-nio-ssh.git", .upToNextMinor(from: "0.15.5")),
    ],
    targets: [
        .target(
            name: "SSHTransport",
            dependencies: ["PluggedInCore", .product(name: "NIOSSH", package: "swift-nio-ssh")]
        ),
        .testTarget(name: "SSHTransportTests", dependencies: ["SSHTransport"]),
    ]
)
