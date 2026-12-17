// swift-tools-version: 6.0
import PackageDescription

let targets: [Target] = [
    .target(name: "DetectiveCore"),
    .target(name: "ScanKit", dependencies: ["DetectiveCore"]),
    .executableTarget(name: "fdetect", dependencies: ["DetectiveCore"]),
    // Fixtures live in Tests/Fixtures and are read via #filePath (not bundled),
    // so the corpus can change without a resource rebuild.
    .testTarget(name: "DetectiveCoreTests", dependencies: ["DetectiveCore"]),
    .testTarget(name: "ScanKitTests", dependencies: ["ScanKit", "DetectiveCore"]),
]

let package = Package(
    name: "DetectiveKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DetectiveCore", targets: ["DetectiveCore"]),
        .library(name: "ScanKit", targets: ["ScanKit"]),
        .executable(name: "fdetect", targets: ["fdetect"]),
    ],
    targets: targets,
    swiftLanguageModes: [.v6]
)
