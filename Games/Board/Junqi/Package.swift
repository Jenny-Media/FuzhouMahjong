// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JunqiCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "JunqiCore", targets: ["JunqiCore"]),
    ],
    dependencies: [.package(path: "../../../Packages/BoardKit")],
    targets: [
        .target(name: "JunqiCore", dependencies: ["BoardKit"]),
        .testTarget(name: "JunqiCoreTests", dependencies: ["JunqiCore", "BoardKit"]),
    ]
)
