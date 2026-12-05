// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Rezmith",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "RezmithCore", targets: ["RezmithCore"]),
        .executable(name: "rezmith", targets: ["rezmith"]),
        .executable(name: "RezmithApp", targets: ["RezmithApp"]),
    ],
    targets: [
        .target(name: "RezmithCore", path: "Sources/RezmithCore"),
        .executableTarget(name: "rezmith", dependencies: ["RezmithCore"], path: "Sources/RezmithCLI"),
        .executableTarget(name: "RezmithApp", dependencies: ["RezmithCore"], path: "Sources/RezmithApp"),
        // Round-trip test harness: swift run rhtest <files…>
        .executableTarget(name: "rhtest", dependencies: ["RezmithCore"], path: "Tests/rhtest"),
    ]
)
