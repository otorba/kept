// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KeptCore",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [.library(name: "KeptCore", targets: ["KeptCore"])],
    targets: [
        .target(name: "KeptCore"),
        .testTarget(name: "KeptCoreTests", dependencies: ["KeptCore"]),
    ]
)
