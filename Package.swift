// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SkyLoop",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SkyLoopCore", targets: ["SkyLoopCore"]),
        .executable(name: "skyloop", targets: ["SkyLoopCLI"]),
        .executable(name: "SkyLoopApp", targets: ["SkyLoopApp"])
    ],
    targets: [
        .target(
            name: "SkyLoopCore",
            path: "Sources/SkyLoopCore"
        ),
        .executableTarget(
            name: "SkyLoopCLI",
            dependencies: ["SkyLoopCore"],
            path: "Sources/SkyLoopCLI"
        ),
        .executableTarget(
            name: "SkyLoopApp",
            dependencies: ["SkyLoopCore"],
            path: "Sources/SkyLoopApp"
        ),
        .testTarget(
            name: "SkyLoopCoreTests",
            dependencies: ["SkyLoopCore"],
            path: "Tests/SkyLoopCoreTests"
        )
    ]
)
