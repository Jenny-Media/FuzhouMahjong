// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GoCore", targets: ["GoCore"]),
    ],
    dependencies: [
        .package(path: "../../../Packages/BoardKit"),
    ],
    targets: [
        .target(name: "GoCore", dependencies: ["BoardKit"]),
        .testTarget(name: "GoCoreTests", dependencies: ["GoCore", "BoardKit"]),
    ]
)
