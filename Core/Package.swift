// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlayerCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PlayerCore", targets: ["PlayerCore"])
    ],
    targets: [
        .target(name: "PlayerCore", resources: [.process("Resources")]),
        .testTarget(name: "PlayerCoreTests", dependencies: ["PlayerCore"], resources: [.copy("Fixtures")]),
    ]
)
