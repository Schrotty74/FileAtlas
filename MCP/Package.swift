// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "fileatlas-mcp",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "WriteLock"),
        .executableTarget(name: "fileatlas-mcp", dependencies: ["WriteLock"], path: "Sources/FileAtlasMCP"),
    ]
)
