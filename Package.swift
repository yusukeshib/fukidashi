// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Fukidashi",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Fukidashi",
            path: "Sources/Fukidashi"
        )
    ]
)
