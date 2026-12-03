// swift-tools-version: 6.0
// Bee Kingdom's game core: card data and (from Phase 1) the rules. No UI, so it can be tested with `swift test`.
import PackageDescription

let package = Package(
    name: "BeeKingdomCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "BeeKingdomCore", targets: ["BeeKingdomCore"])],
    targets: [
        .target(name: "BeeKingdomCore"),
        .testTarget(name: "BeeKingdomCoreTests", dependencies: ["BeeKingdomCore"]),
    ]
)
