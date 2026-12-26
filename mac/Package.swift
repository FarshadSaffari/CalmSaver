// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CalmSaver",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CalmCore"),
        .executableTarget(name: "CalmSaver", dependencies: ["CalmCore"]),
        .testTarget(name: "CalmCoreTests", dependencies: ["CalmCore"]),
    ]
)
