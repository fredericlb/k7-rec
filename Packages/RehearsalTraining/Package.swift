// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RehearsalTraining",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "RehearsalTraining", targets: ["RehearsalTraining"])],
    targets: [
        .target(name: "RehearsalTraining"),
        .testTarget(name: "RehearsalTrainingTests", dependencies: ["RehearsalTraining"]),
    ]
)
