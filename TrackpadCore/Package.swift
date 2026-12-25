// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "TrackpadCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "TrackpadCore", targets: ["TrackpadCore"])],
    targets: [
        .target(name: "TrackpadCore"),
        .testTarget(name: "TrackpadCoreTests", dependencies: ["TrackpadCore"]),
    ]
)
