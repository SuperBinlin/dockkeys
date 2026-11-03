// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockKeys",
    platforms: [.macOS("15.2")],
    products: [.executable(name: "DockKeysP0", targets: ["DockKeysP0"])],
    targets: [
        .target(name: "DockKeysCore"),
        .executableTarget(name: "DockKeysP0", dependencies: ["DockKeysCore"]),
        .testTarget(name: "DockKeysCoreTests", dependencies: ["DockKeysCore"])
    ],
    swiftLanguageModes: [.v5]
)
