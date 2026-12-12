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
        ),
        .library(
            name: "OpenStarAudio",
            targets: ["OpenStarAudio"]
        ),
        .library(
            name: "OpenStarStudio",
            targets: ["OpenStarStudio"]
        ),
        .library(
            name: "OpenStar3D",
            targets: ["OpenStar3D"]
        ),
        .library(
            name: "OpenStarAssets",
            targets: ["OpenStarAssets"]
        ),
        .library(
            name: "OpenStarUI",
            targets: ["OpenStarUI"]
        )
    ],
    targets: [
        .binaryTarget(
            name: "FFmpegKitBinary",
            url: "https://github.com/akashskypatel/ffmpeg-kit-builders/releases/download/v0.11.3-ios/bundle-base-ios-universal-small-lgpl.xcframework.zip",
            checksum: "e96cc1ea0af54360475cd2927b1c19cc11fb411b6dd3f1667fcd52989ae0847f"
        ),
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
            name: "COpenStarFFmpegBridge",
            dependencies: ["FFmpegKitBinary"],
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"),
                .linkedLibrary("c++"),
                .linkedLibrary("resolv")
            ]
        ),
        .target(
            name: "OpenStarFFmpeg",
            dependencies: ["COpenStarFFmpegBridge", "FFmpegKitBinary"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarAudio",
            dependencies: ["OpenStarCore", "OpenStarMetal"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarStudio",
            dependencies: [
                "OpenStarCore",
                "OpenStarQR",
                "OpenStarMetal",
                "OpenStarShaders",
                "OpenStarMotion",
                "OpenStarVision",
                "OpenStarAudio",
                "OpenStarFFmpeg"
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStar3D",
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
            name: "OpenStarAssets",
            dependencies: [],
            resources: [
                .copy("Resources/Pack")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .target(
            name: "OpenStarUI",
            dependencies: [
                "OpenStarCore",
                "OpenStarQR",
                "OpenStarMetal",
                "OpenStarShaders",
                "OpenStarMotion",
                "OpenStarVision",
                "OpenStarAudio",
                "OpenStarFFmpeg",
                "OpenStarStudio",
                "OpenStar3D",
                "OpenStarAssets"
            ],
            resources: [
                .copy("Resources/Editor")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "OpenStar3DAndAssetsTests",
            dependencies: [
                "OpenStar3D",
                "OpenStarAssets",
                "OpenStarMetal",
                "OpenStarShaders",
                "OpenStarStudio"
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarUITests",
            dependencies: [
                "OpenStarUI",
                "OpenStarStudio",
                "OpenStarFFmpeg",
                "OpenStarQR",
                "OpenStarCore"
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarStudioTests",
            dependencies: [
                "OpenStarStudio",
                "OpenStarAudio",
                "OpenStarFFmpeg",
                "OpenStarVision",
                "OpenStarMotion",
                "OpenStarShaders",
                "OpenStarMetal",
                "OpenStarQR",
                "OpenStarCore"
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "OpenStarAudioTests",
            dependencies: ["OpenStarAudio", "OpenStarMetal", "OpenStarCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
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
