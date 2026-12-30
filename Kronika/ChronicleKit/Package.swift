// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChronicleKit",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [
        .library(name: "ChronicleKit", targets: ["ChronicleKit", "DuelKit"])
    ],
    dependencies: [.package(path: "../../Packages/ChessCore")],
    targets: [
        .target(name: "ChronicleKit", dependencies: ["ChessCore"],
                resources: [.process("Resources")]),
        .target(name: "DuelKit", dependencies: ["ChessCore"]),
        .testTarget(name: "DuelKitTests", dependencies: ["DuelKit", "ChronicleKit", "ChessCore"]),
        .testTarget(name: "ChronicleKitTests", dependencies: ["ChronicleKit", "ChessCore"])
    ],
    swiftLanguageModes: [.v6]
)
