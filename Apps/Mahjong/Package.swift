// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FuzhouCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FuzhouCore", targets: ["FuzhouCore"]),
        .library(name: "FuzhouNearby", targets: ["FuzhouNearby"]),
        .library(name: "FuzhouAccess", targets: ["FuzhouAccess"]),
    ],
    dependencies: [
        .package(path: "../../Packages/PlayTogetherKit"),
        .package(path: "../../Packages/PlayTogetherAccess"),
    ],
    targets: [
        .target(name: "FuzhouCore", dependencies: ["PlayTogetherKit"]),
        .target(name: "FuzhouAccess", dependencies: ["PlayTogetherAccess"]),
        .target(name: "FuzhouNearby", dependencies: ["FuzhouCore", "PlayTogetherKit"]),
        .testTarget(name: "FuzhouCoreTests", dependencies: ["FuzhouCore"]),
        .testTarget(name: "FuzhouAccessTests", dependencies: ["FuzhouAccess"]),
        .testTarget(name: "FuzhouNearbyTests", dependencies: ["FuzhouNearby", "FuzhouCore"]),
    ]
)
