// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FretmapCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "FretmapCore", targets: ["FretmapCore"])],
    targets: [
        .target(name: "FretmapCore"),
        .testTarget(name: "FretmapCoreTests", dependencies: ["FretmapCore"]),
    ]
)
