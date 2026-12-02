// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchdot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaunchdotCore", targets: ["LaunchdotCore"]),
        .library(name: "LaunchdotUI", targets: ["LaunchdotUI"]),
        .executable(name: "launchdot", targets: ["launchdot"])
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.3"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0")
    ],
    targets: [
        .target(
            name: "LaunchdotCore",
            dependencies: [.product(name: "Yams", package: "Yams")]
        ),
        .executableTarget(
            name: "launchdot",
            dependencies: [
                "LaunchdotCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/launchdot-cli"
        ),
        .testTarget(
            name: "LaunchdotCoreTests",
            dependencies: ["LaunchdotCore"],
            resources: [.copy("Fixtures")]
        ),
        .target(name: "LaunchdotUI", dependencies: ["LaunchdotCore"]),
        .testTarget(name: "LaunchdotUITests", dependencies: ["LaunchdotUI", "LaunchdotCore"])
    ]
)
