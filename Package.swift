// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuickLabel",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "QuickLabel", targets: ["QuickLabelApp"]),
        .library(name: "QuickLabelCore", targets: ["QuickLabelCore"])
    ],
    targets: [
        .target(name: "QuickLabelCore", resources: [.copy("Resources/Symbols")]),
        .executableTarget(name: "QuickLabelApp", dependencies: ["QuickLabelCore"]),
        .testTarget(name: "QuickLabelCoreTests", dependencies: ["QuickLabelCore"]),
        .testTarget(name: "QuickLabelAppTests", dependencies: ["QuickLabelApp"])
    ]
)
