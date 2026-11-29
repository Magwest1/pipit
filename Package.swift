// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Pipit", platforms: [.macOS(.v14)], products: [
    .executable(name: "Pipit", targets: ["Pipit"])
], dependencies: [
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
], targets: [
    .target(name: "PipitCore"),
    .executableTarget(name: "Pipit", dependencies: ["PipitCore", .product(name: "Sparkle", package: "Sparkle")]),
    .testTarget(name: "PipitCoreTests", dependencies: ["PipitCore"]),
    .testTarget(name: "PipitTests", dependencies: ["Pipit", "PipitCore"])
], swiftLanguageModes: [.v5])
