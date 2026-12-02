// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Finger",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Finger", path: "Sources/Finger")
    ]
)
