// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KeptMCP",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(path: "../../Packages/KeptCore"),
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "1.0.0"),
    ],
    targets: [
        .executableTarget(name: "KeptMCP", dependencies: [
            "KeptCore", .product(name: "MCP", package: "swift-sdk"),
        ]),
        .testTarget(name: "KeptMCPTests", dependencies: ["KeptMCP"]),
    ]
)
