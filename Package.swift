// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MiniDisplay",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "MiniDisplay",
            path: "Sources/MiniDisplay"
        )
    ]
)
