// swift-tools-version: 6.2
// Module boundaries enforce fair play (docs/adr/ADR-0005): Online and OnlineUI must never depend,
// directly or transitively, on Engine, Maia or Coach. scripts/check-fairplay.sh verifies this.
import PackageDescription

let package = Package(
    name: "HussarKit",
    defaultLocalization: "en",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "AppUI", targets: ["AppUI", "OnlineUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/chesskit-app/chesskit-swift.git", exact: "0.9.0"),
    ],
    targets: [
        .target(name: "ChessCore", dependencies: [.product(name: "ChessKit", package: "chesskit-swift")]),
        .target(name: "Persistence", dependencies: ["ChessCore"]),
        .target(name: "Engine", dependencies: ["ChessCore"]),
        .target(name: "Maia", dependencies: ["ChessCore"]),
        .target(name: "Coach", dependencies: ["ChessCore", "Engine"]),
        .target(name: "Training", dependencies: ["ChessCore", "Engine"]),
        .target(name: "Online", dependencies: ["ChessCore"]),
        .target(name: "L10n", resources: [.process("Resources")]),
        .target(name: "BoardUI", dependencies: ["ChessCore", "L10n"], resources: [.process("Resources")]),
        .target(name: "LocalUI", dependencies: ["BoardUI", "ChessCore", "Engine", "Maia", "Coach", "Training", "Persistence", "L10n"]),
        .target(name: "OnlineUI", dependencies: ["BoardUI", "ChessCore", "Online", "Persistence", "L10n"]),
        .target(name: "AppUI", dependencies: ["LocalUI", "OnlineUI", "Online", "BoardUI", "Persistence", "ChessCore", "Coach", "L10n"]),
        .testTarget(name: "ChessCoreTests", dependencies: ["ChessCore"]),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "ChessCore"]),
        .testTarget(name: "L10nTests", dependencies: ["L10n"]),
        .testTarget(name: "OnlineTests", dependencies: ["Online", "ChessCore"]),
        .testTarget(name: "TrainingTests", dependencies: ["Training", "ChessCore", "Engine"]),
        .testTarget(name: "CoachTests", dependencies: ["Coach", "ChessCore", "Engine"], resources: [.copy("Fixtures")]),
        .testTarget(name: "LocalUITests", dependencies: ["LocalUI", "ChessCore", "Engine", "Coach"]),
        .testTarget(name: "EngineTests", dependencies: ["Engine", "ChessCore"]),
        .testTarget(name: "MaiaTests", dependencies: ["Maia", "ChessCore"], resources: [.copy("Fixtures")]),
    ]
)
