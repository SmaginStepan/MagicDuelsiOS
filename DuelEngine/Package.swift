// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DuelEngine",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "DuelEngine", targets: ["DuelEngine"])],
    targets: [
        .target(name: "DuelEngine"),
        .testTarget(name: "DuelEngineTests", dependencies: ["DuelEngine"]),
    ]
)
