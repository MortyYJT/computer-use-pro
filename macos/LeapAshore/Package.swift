// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LeapAshore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CUPBridge"),
        .executableTarget(name: "LeapAshoreDesktop", dependencies: ["CUPBridge"]),
        .testTarget(name: "DesktopTests", dependencies: ["LeapAshoreDesktop"]),
        .executableTarget(name: "LeapAshore", dependencies: ["CUPBridge"]),
        .testTarget(name: "LeapAshoreTests", dependencies: ["LeapAshore"])
    ]
)
