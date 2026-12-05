// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KeptUI",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [.library(name: "KeptUI", targets: ["KeptUI"])],
    targets: [.target(name: "KeptUI")]
)
