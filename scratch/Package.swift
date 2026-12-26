// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "words", platforms: [.macOS(.v26)], dependencies: [.package(path: "../Packages/MothCore")],
    targets: [.executableTarget(name: "words", dependencies: ["MothCore"])], swiftLanguageModes: [.v6])
