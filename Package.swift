// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OneHop",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "OneHop", path: "Sources"),
        .testTarget(name: "OneHopTests", dependencies: ["OneHop"], path: "Tests/OneHopTests"),
    ]
)
