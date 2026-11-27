// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Pipit", platforms: [.macOS(.v14)], products: [
    .executable(name: "Pipit", targets: ["Pipit"])
], targets: [
    .target(name: "PipitCore"),
    .executableTarget(name: "Pipit", dependencies: ["PipitCore"]),
    .testTarget(name: "PipitCoreTests", dependencies: ["PipitCore"]),
    .testTarget(name: "PipitTests", dependencies: ["Pipit", "PipitCore"])
], swiftLanguageModes: [.v5])
