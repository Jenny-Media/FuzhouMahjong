// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PlayTogetherUI",
    platforms: [.iOS(.v17)],
    products: [.library(name: "PlayTogetherUI", targets: ["PlayTogetherUI"])],
    dependencies: [.package(path: "../PlayTogetherKit")],
    targets: [
        .target(name: "PlayTogetherUI", dependencies: ["PlayTogetherKit"]),
    ]
)
