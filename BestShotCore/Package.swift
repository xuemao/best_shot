// swift-tools-version: 6.0
// Platform-independent logic for Best Shot (segmentation, scoring, reasons, skip memory).
// Pure Foundation, so it builds and tests on macOS, iOS and Linux.
import PackageDescription

let package = Package(
    name: "BestShotCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BestShotCore", targets: ["BestShotCore"]),
    ],
    targets: [
        .target(name: "BestShotCore"),
        .testTarget(name: "BestShotCoreTests", dependencies: ["BestShotCore"]),
    ]
)
