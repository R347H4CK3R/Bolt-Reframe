// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "FlashCore", platforms: [.iOS("26.0"), .macOS(.v14)], products: [
    .library(name: "FlashCore", targets: ["FlashCore"]),
], targets: [
    .target(name: "FlashCore"),
    .testTarget(name: "FlashCoreTests", dependencies: ["FlashCore"]),
])
