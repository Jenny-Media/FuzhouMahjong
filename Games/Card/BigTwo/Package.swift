// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BigTwoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BigTwoCore", targets: ["BigTwoCore"])],
    dependencies: [.package(path: "../../../Packages/CardKit")],
    targets: [
        .target(name: "BigTwoCore", dependencies: ["CardKit"]),
        .testTarget(name: "BigTwoCoreTests", dependencies: ["BigTwoCore", "CardKit"]),
    ]
)
