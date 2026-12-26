// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "RehearsalPush",
  platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17)],
  products: [.library(name: "RehearsalPush", targets: ["RehearsalPush"])],
  targets: [
    .target(name: "RehearsalPush"),
    .testTarget(name: "RehearsalPushTests", dependencies: ["RehearsalPush"]),
  ]
)
