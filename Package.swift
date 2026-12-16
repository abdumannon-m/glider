// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Glider",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic with no Mac UI: tested by `swift test`.
        .target(name: "GliderCore"),
        // The app: panel, overlay, screen capture, mouse and keyboard, voice.
        .executableTarget(name: "Glider", dependencies: ["GliderCore"]),
        // A tiny window with one button, used to check that clicks land where we aim.
        .executableTarget(name: "GliderFixture"),
        .testTarget(name: "GliderCoreTests", dependencies: ["GliderCore"]),
    ]
)
