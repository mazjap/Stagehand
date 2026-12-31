// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "StagehandCore",
    platforms: [
        .macOS("27.0"),
        .iOS("27.0"),
    ],
    products: [
        // NOTE: - The CLI is in the same product as the core, so the app links one product and gets both.
        .library(name: "StagehandCore", targets: ["StagehandCore", "StagehandCLI"]),
        .executable(name: "stagehand", targets: ["stagehand"]),
    ],
    dependencies: [
        .package(name: "Stagehand", path: "../../.."),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.0"),
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.19.0"),
    ],
    targets: [
        .target(
            name: "StagehandCore",
            dependencies: [
                .product(name: "StagehandModel", package: "Stagehand"),
                .product(name: "Dependencies", package: "swift-dependencies"),
                .product(name: "DependenciesMacros", package: "swift-dependencies"),
            ]
        ),
        .target(
            name: "StagehandCLI",
            dependencies: [
                "StagehandCore",
                .product(name: "StagehandModel", package: "Stagehand"),
                .product(name: "ArgumentParser", package: "swift-argument-parser", condition: .when(platforms: [.macOS])),
                .product(name: "Dependencies", package: "swift-dependencies"),
            ],
            resources: [.copy("Documentation")]
        ),
        .executableTarget(name: "stagehand", dependencies: ["StagehandCLI"]),
        .testTarget(
            name: "StagehandCoreTests",
            dependencies: [
                "StagehandCore",
                .product(name: "StagehandModel", package: "Stagehand"),
                .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            exclude: ["__Snapshots__"],
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "StagehandCLITests",
            dependencies: [
                "StagehandCLI",
                "StagehandCore",
                .product(name: "StagehandModel", package: "Stagehand"),
                .product(name: "ArgumentParser", package: "swift-argument-parser", condition: .when(platforms: [.macOS])),
                .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
