// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacSweep",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MacSweepCore",
            targets: ["MacSweepCore"]
        ),
        .executable(
            name: "MacSweep",
            targets: ["MacSweep"]
        )
    ],
    targets: [
        .target(
            name: "MacSweepCore",
            path: "Sources/MacSweepCore"
        ),
        .executableTarget(
            name: "MacSweep",
            dependencies: ["MacSweepCore"],
            path: "Sources/MacSweep"
        ),
        .testTarget(
            name: "MacSweepTests",
            dependencies: ["MacSweepCore"],
            path: "Tests/MacSweepTests"
        )
    ]
)
