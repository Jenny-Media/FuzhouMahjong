// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JunqiCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "JunqiCore", targets: ["JunqiCore"]),
    ],
    targets: [
        .target(name: "JunqiCore"),
        .testTarget(name: "JunqiCoreTests", dependencies: ["JunqiCore"]),
    ]
)
