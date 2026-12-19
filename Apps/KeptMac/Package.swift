// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KeptMac",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(path: "../../Packages/KeptCore"),
        .package(path: "../../Packages/KeptUI"),
    ],
    targets: [
        .executableTarget(name: "Kept", dependencies: ["KeptCore", "KeptUI"]),
        .testTarget(name: "KeptTests", dependencies: ["Kept"]),
    ]
)
