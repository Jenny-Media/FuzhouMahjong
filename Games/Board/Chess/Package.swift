// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChessCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ChessCore", targets: ["ChessCore"])],
    dependencies: [.package(path: "../../../Packages/BoardKit")],
    targets: [
        .target(name: "ChessCore", dependencies: ["BoardKit"]),
        .testTarget(name: "ChessCoreTests", dependencies: ["ChessCore"]),
    ]
)
