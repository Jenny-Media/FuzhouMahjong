// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "XiangqiCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "XiangqiCore", targets: ["XiangqiCore"]),
    ],
    targets: [
        .target(name: "XiangqiCore"),
        .testTarget(name: "XiangqiCoreTests", dependencies: ["XiangqiCore"]),
    ]
)
