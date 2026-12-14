// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MemoWidget",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MemoWidget", targets: ["MemoWidget"])
    ],
    targets: [
        .executableTarget(
            name: "MemoWidget",
            path: "Sources/MemoWidget"
        )
    ]
)
