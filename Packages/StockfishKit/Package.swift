// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StockfishKit",
    platforms: [.macOS(.v14), .iOS("26.0")],
    products: [.library(name: "StockfishKit", targets: ["StockfishKit"])],
    dependencies: [.package(path: "../ChessCore")],
    targets: [
        .target(
            name: "CStockfish",
            exclude: ["stockfish/main.cpp", "stockfish/universal", "stockfish/Makefile"],
            publicHeadersPath: ".",
            cxxSettings: [
                .define("NNUE_EMBEDDING_OFF"),
                .define("NDEBUG"),
                .define("IS_64BIT"),
                .define("USE_POPCNT"),
                // NNUE must stay optimized even in the app's Debug configuration.
                .unsafeFlags(["-O3"]),
                // iPhone (A16 / A18): NEON + dot product for the NNUE inference.
                // Only for arm64 slices (the iOS Simulator on an Intel Mac is x86_64).
                .unsafeFlags([
                    "-Xarch_arm64", "-march=armv8.2-a+dotprod",
                    "-Xarch_arm64", "-DUSE_NEON=8",
                    "-Xarch_arm64", "-DUSE_NEON_DOTPROD",
                ], .when(platforms: [.iOS]))
            ]
        ),
        .target(
            name: "StockfishKit",
            dependencies: ["CStockfish", .product(name: "ChessCore", package: "ChessCore")]
        ),
        .testTarget(name: "StockfishKitTests", dependencies: ["StockfishKit", "ChessCore"])
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .cxx17
)
