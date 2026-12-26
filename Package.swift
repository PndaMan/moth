// swift-tools-version: 6.2
import PackageDescription

// For other apps: add this repository as a package and take `MothKit`. Moth itself builds from project.yml.
let package = Package(
    name: "moth",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [.library(name: "MothKit", targets: ["MothKit"])],
    targets: [
        .target(name: "MothCore", path: "Packages/MothCore/Sources/MothCore"),
        .target(name: "MothWire", dependencies: ["MothCore"], path: "Packages/MothKit/Sources/MothWire"),
        .target(name: "MothKit", dependencies: ["MothCore", "MothWire"], path: "Packages/MothKit/Sources/MothKit"),
    ],
    swiftLanguageModes: [.v6]
)
