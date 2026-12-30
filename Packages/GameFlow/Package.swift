// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GameFlow",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [.library(name: "GameFlow", targets: ["GameFlow"])],
    dependencies: [.package(path: "../ChessCore")],
    targets: [
        .target(name: "GameFlow", dependencies: [.product(name: "ChessCore", package: "ChessCore")]),
        .testTarget(name: "GameFlowTests", dependencies: ["GameFlow", "ChessCore"])
    ],
    swiftLanguageModes: [.v6]
)
