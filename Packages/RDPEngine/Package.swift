// swift-tools-version: 6.2
import Foundation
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

// FreeRDP is too large to commit and is built by a script. Until that has run, the package still builds and
// offers no RDP engine. See README.md.
let freeRDP = "Artifacts/FreeRDP.xcframework"
if FileManager.default.fileExists(atPath: Context.packageDirectory + "/" + freeRDP) {
    package.targets += [
        .binaryTarget(name: "FreeRDP", path: freeRDP),
        .target(
            name: "CFreeRDPBridge",
            dependencies: ["FreeRDP"],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"),
            ]
        ),
    ]
    for target in package.targets where ["RDPEngine", "RDPEngineTests"].contains(target.name) {
        target.dependencies.append("CFreeRDPBridge")
        target.swiftSettings = [.define("FREERDP")]
    }
}
