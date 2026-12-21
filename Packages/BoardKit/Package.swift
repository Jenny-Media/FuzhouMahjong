// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BoardKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BoardKit", targets: ["BoardKit"]),
    ],
    targets: [
        .target(name: "BoardKit"),
        .testTarget(name: "BoardKitTests", dependencies: ["BoardKit"]),
    ]
)
