// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIBrief",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "AIBriefCore",
            targets: ["AIBriefCore"]
        ),
        .executable(
            name: "AIBrief",
            targets: ["AIBrief"]
        )
    ],
    targets: [
        .target(
            name: "AIBriefCore",
            path: "Sources/AIBriefCore"
        ),
        .executableTarget(
            name: "AIBrief",
            dependencies: ["AIBriefCore"],
            path: "Sources/AIBrief"
        ),
        .testTarget(
            name: "AIBriefCoreTests",
            dependencies: ["AIBriefCore"],
            path: "Tests/AIBriefCoreTests"
        )
    ]
)
