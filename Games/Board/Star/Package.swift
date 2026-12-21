// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StarCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "StarCore", targets: ["StarCore"]),
    ],
    dependencies: [
        .package(path: "../../../Packages/BoardKit"),
    ],
    targets: [
        .target(name: "StarCore", dependencies: ["BoardKit"]),
        .testTarget(name: "StarCoreTests", dependencies: ["StarCore", "BoardKit"]),
    ]
)
