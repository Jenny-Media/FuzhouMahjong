// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GomokuCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GomokuCore", targets: ["GomokuCore"]),
    ],
    dependencies: [.package(path: "../../../Packages/BoardKit")],
    targets: [
        .target(name: "GomokuCore", dependencies: ["BoardKit"]),
        .testTarget(name: "GomokuCoreTests", dependencies: ["GomokuCore"]),
    ]
)
