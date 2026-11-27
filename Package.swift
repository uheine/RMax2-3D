// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Rokid3DView",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Rokid3DView",
            path: "Sources/Rokid3DView"
        )
    ]
)
