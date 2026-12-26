// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GhostLockMac",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "GhostLockMac", targets: ["GhostLockMac"])],
    targets: [.executableTarget(name: "GhostLockMac", path: "Sources/GhostLockMac")]
)
