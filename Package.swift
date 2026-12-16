// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Kestrel",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "KestrelCore", targets: ["KestrelCore"]),
        .executable(name: "Kestrel", targets: ["Kestrel"]),
        .executable(name: "kestrel-cli", targets: ["kestrel-cli"]),
    ],
    targets: [
        // Everything that does not touch the screen, the mouse or AppKit: the command
        // language, stream parsing, model clients and the agent loop. Fully unit tested.
        .target(name: "KestrelCore"),
        // The macOS app: screen stream, mouse and keyboard, overlay, voice, settings.
        .executableTarget(name: "Kestrel", dependencies: ["KestrelCore"]),
        // Headless tool: run the agent on a still image (dry run), calibrate a model's
        // coordinates, test a connection.
        .executableTarget(name: "kestrel-cli", dependencies: ["KestrelCore"]),
        .testTarget(name: "KestrelCoreTests", dependencies: ["KestrelCore"]),
    ],
    swiftLanguageModes: [.v5]
)
