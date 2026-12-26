// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Hunch",
    platforms: [.macOS(.v15)],
    targets: [
        // The thinking: history, prompt, reading the answer, dither maths. No UI, no system calls.
        .target(name: "HunchCore"),
        .executableTarget(
            name: "Hunch", dependencies: ["HunchCore"],
            swiftSettings: [.defaultIsolation(MainActor.self), .enableUpcomingFeature("NonisolatedNonsendingByDefault")]),
        .testTarget(name: "HunchCoreTests", dependencies: ["HunchCore"]),
    ]
)
