// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacPilotDesktop",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MacPilotDesktop", targets: ["MacPilotDesktop"])
    ],
    targets: [
        .target(
            name: "MacPilotCore",
            path: "Sources/MacPilotCore"
        ),
        .executableTarget(
            name: "MacPilotDesktop",
            dependencies: ["MacPilotCore"],
            path: "Sources/MacPilotDesktop"
        ),
        .executableTarget(
            name: "MacPilotSelfTests",
            dependencies: ["MacPilotCore"],
            path: "Tests/MacPilotSelfTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
