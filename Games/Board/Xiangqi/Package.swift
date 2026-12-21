// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "XiangqiCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "XiangqiCore", targets: ["XiangqiCore"]),
    ],
    dependencies: [.package(path: "../../../Packages/BoardKit")],
    targets: [
        .target(name: "XiangqiCore", dependencies: ["BoardKit"]),
        .testTarget(name: "XiangqiCoreTests", dependencies: ["XiangqiCore"]),
    ]
)
