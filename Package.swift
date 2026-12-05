// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ResourceHackerMac",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "RHCore", targets: ["RHCore"]),
        .executable(name: "reshacker", targets: ["reshacker"]),
        .executable(name: "ResourceHacker", targets: ["ResourceHacker"]),
    ],
    targets: [
        .target(name: "RHCore", path: "Sources/RHCore"),
        .executableTarget(name: "reshacker", dependencies: ["RHCore"], path: "Sources/reshacker"),
        // Round-trip test harness: swift run rhtest <files…>
        .executableTarget(name: "rhtest", dependencies: ["RHCore"], path: "Tests/rhtest"),
        .executableTarget(name: "ResourceHacker", dependencies: ["RHCore"], path: "Sources/ResourceHacker"),
    ]
)
