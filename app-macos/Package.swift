// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SkrepaTunnel",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SkrepaTunnel", targets: ["SkrepaTunnel"])
    ],
    targets: [
        .executableTarget(
            name: "SkrepaTunnel",
            path: "Sources/SkrepaTunnel"
        )
    ]
)
