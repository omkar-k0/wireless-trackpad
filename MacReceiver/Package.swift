// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MacReceiver",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ReceiverKit", targets: ["ReceiverKit"]),
        .executable(name: "TrackpadReceiver", targets: ["TrackpadReceiver"]),
        .executable(name: "LoopbackSender", targets: ["LoopbackSender"]),
    ],
    dependencies: [.package(path: "../TrackpadCore")],
    targets: [
        .target(name: "ReceiverKit", dependencies: ["TrackpadCore"]),
        .executableTarget(name: "TrackpadReceiver", dependencies: ["ReceiverKit"]),
        .executableTarget(name: "LoopbackSender", dependencies: ["ReceiverKit", "TrackpadCore"]),
        .testTarget(name: "ReceiverKitTests", dependencies: ["ReceiverKit", "TrackpadCore"]),
    ]
)
