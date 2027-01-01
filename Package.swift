// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CodeLurk",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ReaderCore"),
        .target(name: "ReaderUI", dependencies: ["ReaderCore"]),
        .executableTarget(name: "CodeLurk", dependencies: ["ReaderUI"]),
        // Plain executables so checks run without a full Xcode install.
        .executableTarget(name: "CoreChecks", dependencies: ["ReaderCore"]),
        .executableTarget(name: "Probe", dependencies: ["ReaderCore"]),
        .executableTarget(name: "UIChecks", dependencies: ["ReaderUI", "ReaderCore"]),
    ]
)
