// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlayTogetherKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PlayTogetherKit", targets: ["PlayTogetherKit"])],
    targets: [
        .target(name: "PlayTogetherKit"),
        .testTarget(name: "PlayTogetherKitTests", dependencies: ["PlayTogetherKit"]),
    ]
)
