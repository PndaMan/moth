// swift-tools-version: 6.2
import PackageDescription

// Plain Swift with no Apple-only framework, so `swift test` runs on Linux too.
let package = Package(
    name: "MothCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [.library(name: "MothCore", targets: ["MothCore"])],
    targets: [
        .target(name: "MothCore"),
        .testTarget(name: "MothCoreTests", dependencies: ["MothCore"], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
