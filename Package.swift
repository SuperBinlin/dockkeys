// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockKeys",
    defaultLocalization: "en",
    platforms: [.macOS("15.2")], // P1 development floor; only macOS 27.2 has runtime verification.
    products: [.executable(name: "DockKeysP0", targets: ["DockKeysP0"]), .executable(name: "DockKeys", targets: ["DockKeys"])],
    targets: [
        .target(name: "DockKeysCore", resources: [.process("Resources")]),
        .executableTarget(name: "DockKeysP0", dependencies: ["DockKeysCore"]),
        .executableTarget(name: "DockKeys", dependencies: ["DockKeysCore"], path: "Sources/DockKeysP1"),
        .testTarget(name: "DockKeysCoreTests", dependencies: ["DockKeysCore"]),
        .testTarget(name: "DockKeysSystemTests", dependencies: ["DockKeys", "DockKeysCore"])
    ],
    swiftLanguageModes: [.v5]
)
