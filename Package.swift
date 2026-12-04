// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MacOsBeat",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "KreoCore", targets: ["KreoCore"]),
        .library(name: "AudioEngine", targets: ["AudioEngine"]),
        .library(name: "ColorEngine", targets: ["ColorEngine"]),
        .library(name: "Visualizers", targets: ["Visualizers"]),
        .executable(name: "MacOsBeat", targets: ["KreoBeatApp"]),
        .executable(name: "macos-beat-cli", targets: ["KreoBeatCLI"])
    ],
    targets: [
        .target(
            name: "KreoCore",
            path: "Sources/KreoCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .target(
            name: "AudioEngine",
            dependencies: ["KreoCore"],
            path: "Sources/AudioEngine",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Accelerate")
            ]
        ),
        .target(
            name: "CMediaRemoteShim",
            path: "Sources/CMediaRemoteShim",
            publicHeadersPath: "include"
        ),
        .target(
            name: "ColorEngine",
            dependencies: ["KreoCore", "CMediaRemoteShim"],
            path: "Sources/ColorEngine",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .target(
            name: "Visualizers",
            dependencies: ["KreoCore", "AudioEngine", "ColorEngine"],
            path: "Sources/Visualizers"
        ),
        .executableTarget(
            name: "KreoBeatApp",
            dependencies: ["KreoCore", "AudioEngine", "ColorEngine", "Visualizers"],
            path: "Sources/KreoBeatApp",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "KreoBeatCLI",
            dependencies: ["KreoCore", "AudioEngine", "ColorEngine", "Visualizers"],
            path: "Sources/KreoBeatCLI"
        ),
        .testTarget(
            name: "KreoBeatTests",
            dependencies: ["KreoCore", "AudioEngine", "ColorEngine", "Visualizers"],
            path: "Tests/KreoBeatTests"
        )
    ]
)
