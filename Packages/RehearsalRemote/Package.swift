// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "RehearsalRemote",
  platforms: [.iOS(.v17), .macOS(.v14), .tvOS(.v17)],
  products: [.library(name: "RehearsalRemote", targets: ["RehearsalRemote"])],
  targets: [
    .target(name: "RehearsalRemote"),
    .testTarget(name: "RehearsalRemoteTests", dependencies: ["RehearsalRemote"]),
  ]
)
