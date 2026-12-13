// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrismShot",
    platforms: [.macOS("15.2")],
    targets: [
        .executableTarget(name: "PrismShot"),
        .testTarget(name: "PrismShotTests", dependencies: ["PrismShot"]),
    ],
    swiftLanguageModes: [.v5]
)
