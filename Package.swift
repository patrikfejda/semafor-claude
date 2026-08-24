// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Semafor",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Semafor",
            path: "Sources/Semafor"
        )
    ]
)
