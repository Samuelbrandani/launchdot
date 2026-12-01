// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchdot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaunchdotCore", targets: ["LaunchdotCore"])
    ],
    targets: [
        .target(name: "LaunchdotCore"),
        .testTarget(
            name: "LaunchdotCoreTests",
            dependencies: ["LaunchdotCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)
