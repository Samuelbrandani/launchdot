// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchdot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaunchdotCore", targets: ["LaunchdotCore"]),
        .library(name: "LaunchdotUI", targets: ["LaunchdotUI"])
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.3")
    ],
    targets: [
        .target(
            name: "LaunchdotCore",
            dependencies: [.product(name: "Yams", package: "Yams")]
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
