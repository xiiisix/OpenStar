import Foundation
import simd

// MARK: - Byte-Exact Uniform Structs for Effects #1 - #19 (Zero SIMD3/float3 fields)

/// #1 Motion Tile (32 bytes)
public struct MotionTileUniforms: Sendable {
    public var tileWidth: Float = 1.0
    public var tileHeight: Float = 1.0
    public var phaseRadians: Float = 0.0
    public var mixAmount: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var mirrorEdges: UInt32 = 1
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #2 Camera Shake (48 bytes)
public struct CameraShakeUniforms: Sendable {
    public var frequency: Float = 6.0
    public var amplitude: Float = 0.25
    public var xWeight: Float = 1.0
    public var yWeight: Float = 1.0
    public var rotWeight: Float = 0.4
    public var zoomWeight: Float = 0.2
    public var skewWeight: Float = 0.1
    public var timeSeconds: Float = 0.0
    public var seed: UInt32 = 42
    public var motionBlurSamples: UInt32 = 8
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #3 Twitch / Jitter (48 bytes)
public struct TwitchJitterUniforms: Sendable {
    public var speed: Float = 8.0
    public var amount: Float = 0.35
    public var scaleSpike: Float = 0.4
    public var positionSpike: Float = 0.25
    public var exposureFlash: Float = 0.5
    public var rgbSplit: Float = 0.3
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var seed: UInt32 = 17
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #4 Directional Motion Blur & Radial Zoom Blur (32 bytes)
public struct MotionZoomBlurUniforms: Sendable {
    public var mode: UInt32 = 1
    public var samples: UInt32 = 16
    public var angleRadians: Float = 0.0
    public var distance: Float = 0.25
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #5 Spin / Swirl Transition (32 bytes)
public struct SpinSwirlUniforms: Sendable {
    public var angleRadians: Float = 0.0
    public var swirlStrength: Float = 0.0
    public var radialBlur: Float = 0.4
    public var mixAmount: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var mirrorEdges: UInt32 = 1
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #6 3D Cube / 3D Box (96 bytes)
public struct Cube3DUniforms: Sendable {
    public var invRotMatrix: simd_float4x4 = matrix_identity_float4x4
    public var perspectiveFOVRadians: Float = 55.0 * (.pi / 180.0)
    public var spacing: Float = 1.0
    public var lightIntensity: Float = 0.85
    public var shadowStrength: Float = 0.5
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #7 3D Flip / Page Curl / Card Fold (32 bytes)
public struct FlipPageCurl3DUniforms: Sendable {
    public var style: UInt32 = 0
    public var axis: UInt32 = 0
    public var progress: Float = 0.25
    public var curlRadius: Float = 0.15
    public var perspectiveFOVRadians: Float = 50.0 * (.pi / 180.0)
    public var specularStrength: Float = 0.6
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #8 Split Screen / Grid / Multi-Clone (64 bytes)
public struct SplitScreenGridUniforms: Sendable {
    public var layout: UInt32 = 2
    public var historyCount: UInt32 = 1
    public var currentSlice: UInt32 = 0
    public var ringCapacity: UInt32 = 32
    public var cellDelay: Float = 2.0
    public var dividerWidth: Float = 0.004
    public var cellScale: Float = 1.0
    public var phase: Float = 0.0
    public var dividerColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #9 Echo / Ghost Trail / Motion Strobe (32 bytes)
public struct EchoGhostTrailUniforms: Sendable {
    public var echoCount: UInt32 = 5
    public var frameDelay: UInt32 = 2
    public var blendMode: UInt32 = 1
    public var historyCount: UInt32 = 1
    public var currentSlice: UInt32 = 0
    public var ringCapacity: UInt32 = 32
    public var decay: Float = 0.65
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #10 Slit-Scan / Time Displacement (32 bytes)
public struct SlitScanUniforms: Sendable {
    public var pattern: UInt32 = 0
    public var maxFrameOffset: UInt32 = 15
    public var historyCount: UInt32 = 1
    public var currentSlice: UInt32 = 0
    public var ringCapacity: UInt32 = 32
    public var waveFrequency: Float = 1.0
    public var phase: Float = 0.0
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #11 Wave Warp (48 bytes)
public struct WaveWarpUniforms: Sendable {
    public var waveType: UInt32 = 0
    public var pinEdges: UInt32 = 0
    public var height: Float = 0.06
    public var width: Float = 0.25
    public var directionRadians: Float = .pi * 0.5
    public var speed: Float = 1.5
    public var phase: Float = 0.0
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #12 Ripple (48 bytes)
public struct RippleUniforms: Sendable {
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var radius: Float = 0.45
    public var amplitude: Float = 0.04
    public var frequency: Float = 18.0
    public var damping: Float = 2.5
    public var speed: Float = 4.0
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #13 Turbulent Displace (32 bytes)
public struct TurbulentDisplaceUniforms: Sendable {
    public var offset: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var amount: Float = 0.2
    public var size: Float = 0.35
    public var evolution: Float = 0.0
    public var mixAmount: Float = 1.0
    public var complexity: UInt32 = 4
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #14 Pinch / Bulge & Twirl / Vortex (32 bytes)
public struct PinchBulgeTwirlUniforms: Sendable {
    public var mode: UInt32 = 0
    public var radius: Float = 0.5
    public var strength: Float = 0.5
    public var angleRadians: Float = .pi
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #15 Fisheye / Optical Lens Distortion (32 bytes)
public struct FisheyeLensUniforms: Sendable {
    public var fov: Float = 0.65
    public var chromaticFringe: Float = 0.15
    public var zoom: Float = 1.0
    public var mixAmount: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0

    public init() {}
}

/// #16 Perspective Corner Pin / 4-Point Warp (96 bytes)
public struct CornerPinUniforms: Sendable {
    public var invHomographyCol0: SIMD4<Float> = SIMD4<Float>(1, 0, 0, 0)
    public var invHomographyCol1: SIMD4<Float> = SIMD4<Float>(0, 1, 0, 0)
    public var invHomographyCol2: SIMD4<Float> = SIMD4<Float>(0, 0, 1, 0)
    public var corners01: SIMD4<Float> = SIMD4<Float>(0, 0, 1, 0)
    public var corners23: SIMD4<Float> = SIMD4<Float>(0, 1, 1, 1)
    public var perspectiveCorrect: UInt32 = 1
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #17 Liquify / Smudge Mesh (16 bytes)
public struct LiquifyMeshUniforms: Sendable {
    public var intensity: Float = 1.0
    public var mixAmount: Float = 1.0
    public var smoothEdges: UInt32 = 1
    public var _pad0: Float = 0.0

    public init() {}
}

/// #18 Mirror & Kaleidoscope (32 bytes)
public struct MirrorKaleidoscopeUniforms: Sendable {
    public var mode: UInt32 = 3
    public var segments: UInt32 = 6
    public var angleRadians: Float = 0.0
    public var zoom: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #19 Spherize / Cylinder Wrap (32 bytes)
public struct SpherizeCylinderUniforms: Sendable {
    public var shape: UInt32 = 0
    public var radius: Float = 0.85
    public var rotXRadians: Float = 0.0
    public var rotYRadians: Float = 0.0
    public var shading: Float = 0.35
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0

    public init() {}
}
