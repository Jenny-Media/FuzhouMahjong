// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlayTogetherAccess",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PlayTogetherAccess", targets: ["PlayTogetherAccess"])],
    targets: [
        .target(name: "PlayTogetherAccess"),
        .testTarget(name: "PlayTogetherAccessTests", dependencies: ["PlayTogetherAccess"]),
    ]
)
