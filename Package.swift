// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CameraDesk",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "CameraDesk"),
        .testTarget(name: "CameraDeskTests", dependencies: ["CameraDesk"])
    ]
)
