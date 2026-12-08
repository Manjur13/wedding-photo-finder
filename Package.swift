// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PhotoFinder",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PhotoFinder", path: "Sources/PhotoFinder")
    ],
    swiftLanguageVersions: [.v5]
)
