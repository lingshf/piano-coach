// swift-tools-version:6.0
import PackageDescription

// Platform-independent parts of the Apple app, one target per domain context (docs/domain.md).
// They build and test on Linux and Windows too; platform code (CoreMIDI, AVFoundation, SwiftUI)
// lives in the app target generated from project.yml.
let package = Package(
    name: "PianoCoachCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Practice", targets: ["Practice"]),
        .library(name: "ScoreCore", targets: ["ScoreCore"]),
        .library(name: "InputCore", targets: ["InputCore"]),
        .library(name: "PlaybackCore", targets: ["PlaybackCore"]),
    ],
    targets: [
        .target(name: "Practice", path: "Practice"),
        .target(name: "ScoreCore", dependencies: ["Practice"], path: "Score/Core"),
        .target(name: "InputCore", path: "Input/Core"),
        .target(name: "PlaybackCore", dependencies: ["Practice", "ScoreCore"], path: "Playback/Core"),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Practice", "ScoreCore", "InputCore", "PlaybackCore"],
            path: "Tests/CoreTests"
        ),
    ]
)
