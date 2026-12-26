// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RehearsalReceive",
    platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17)],
    products: [.library(name: "RehearsalReceive", targets: ["RehearsalReceive"])],
    dependencies: [.package(path: "../RehearsalPush"), .package(path: "../RehearsalRemote"), .package(path: "../RehearsalStore")],
    targets: [
        .target(name: "RehearsalReceive", dependencies: ["RehearsalPush", "RehearsalRemote", "RehearsalStore"]),
        .testTarget(name: "RehearsalReceiveTests", dependencies: ["RehearsalReceive"]),
    ]
)
