// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ArrangeCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ArrangeCore", targets: ["ArrangeCore"]),
    ],
    targets: [
        .target(name: "ArrangeCore"),
        .testTarget(name: "ArrangeCoreTests", dependencies: ["ArrangeCore"]),
    ]
)
