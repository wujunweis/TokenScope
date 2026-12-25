// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TokenScope",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TokenScope", targets: ["TokenScope"])],
    targets: [
        .target(name: "UsageCore"),
        .executableTarget(name: "TokenScope", dependencies: ["UsageCore"]),
        .testTarget(name: "UsageCoreTests", dependencies: ["UsageCore"])
    ]
)
