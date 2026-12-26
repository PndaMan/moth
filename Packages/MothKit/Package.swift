// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MothKit",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "MothKit", targets: ["MothKit"]),
        .library(name: "MothWire", targets: ["MothWire"]),
    ],
    dependencies: [.package(path: "../MothCore")],
    targets: [
        // Both ends of the hand-over between a recorded app and Moth.
        .target(name: "MothWire", dependencies: ["MothCore"]),
        // What goes into the recorded app.
        .target(name: "MothKit", dependencies: ["MothCore", "MothWire"]),
        .testTarget(name: "MothKitTests", dependencies: ["MothKit", "MothWire", "MothCore"]),
    ],
    swiftLanguageModes: [.v6]
)
