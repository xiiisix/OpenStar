// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "OpenStar",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "OpenStarCore",
            targets: ["OpenStarCore"]
        ),
        .library(
            name: "OpenStarQR",
            targets: ["OpenStarQR"]
        ),
        .library(
            name: "OpenStarMetal",
            targets: ["OpenStarMetal"]
        ),
        .library(
            name: "OpenStarShaders",
            targets: ["OpenStarShaders"]
        ),
        .library(
            name: "OpenStarMotion",
            targets: ["OpenStarMotion"]
        ),
        .library(
            name: "OpenStarVision",
            targets: ["OpenStarVision"]
        ),
        .library(
            name: "OpenStarFFmpeg",
            targets: ["OpenStarFFmpeg"]
        )
        // Future Phase 7-8 library products:
        // .library(name: "OpenStarAudio", targets: ["OpenStarAudio"]),       // Phase 7: Multi-track audio mixer, DSP FX, vDSP waveform & FFT Beat Linker
        // .library(name: "OpenStarUI", targets: ["OpenStarUI"])              // Phase 8: SwiftUI ProMotion Editor Workspace, Camera Recorder & AVAssetWriter exporter
    ],
    dependencies: [
        // FFmpeg 6.0 (LGPL-3.0) prebuilt XCFrameworks + Swift API (ios-arm64 + ios-arm64_x86_64-simulator)
        .package(url: "https://github.com/jaywcjlove/ffmpeg-kit.git", exact: "1.7.0")
    ],
    targets: [
        .target(
            name: "OpenStarCore",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarQR",
            dependencies: ["OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarMetal",
            dependencies: ["OpenStarCore"],
            resources: [
                .process("Shaders")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarShaders",
            dependencies: ["OpenStarCore", "OpenStarMetal"],
            resources: [
                .process("Shaders")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarMotion",
            dependencies: ["OpenStarCore", "OpenStarMetal"],
            resources: [
                .process("Shaders")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarVision",
            dependencies: ["OpenStarCore", "OpenStarMetal", "OpenStarMotion"],
            resources: [
                .process("Shaders")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarFFmpeg",
            dependencies: [
                .product(name: "ffmpegkit", package: "ffmpeg-kit")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ],
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"),
                .linkedLibrary("z"),
                .linkedLibrary("bz2"),
                .linkedLibrary("iconv"),
                .linkedLibrary("c++")
            ]
        ),
        .testTarget(
            name: "OpenStarFFmpegTests",
            dependencies: ["OpenStarFFmpeg"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarCoreTests",
            dependencies: ["OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarQRTests",
            dependencies: ["OpenStarQR", "OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarMetalTests",
            dependencies: ["OpenStarMetal", "OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarShadersTests",
            dependencies: ["OpenStarShaders", "OpenStarMetal", "OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarMotionTests",
            dependencies: ["OpenStarMotion", "OpenStarMetal", "OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarVisionTests",
            dependencies: ["OpenStarVision", "OpenStarMetal", "OpenStarMotion", "OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
