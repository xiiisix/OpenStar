import Foundation
import simd

// MARK: - Byte-Exact Uniform Structs for Effects #40 - #50 (Zero SIMD3/float3 fields)

/// #40 Kuwahara Oil Paint (16 bytes)
public struct KuwaharaOilPaintUniforms: Sendable {
    public var radius: UInt32 = 4
    public var sharpness: Float = 0.65
    public var saturationBoost: Float = 1.25
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #41 Thermal Infrared (16 bytes)
public struct ThermalInfraredUniforms: Sendable {
    public var palette: UInt32 = 0
    public var contrast: Float = 1.25
    public var heatShift: Float = 0.0
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #42 Pencil Sketch & Charcoal (48 bytes)
public struct PencilSketchUniforms: Sendable {
    public var paperTint: SIMD4<Float> = SIMD4<Float>(0.96, 0.94, 0.88, 1.0)
    public var inkColor: SIMD4<Float> = SIMD4<Float>(0.1, 0.1, 0.12, 1.0)
    public var strokeDensity: Float = 1.0
    public var edgeStrength: Float = 1.15
    public var colorBlend: Float = 0.2
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #43 Emboss & Metallic Relief (32 bytes)
public struct EmbossReliefUniforms: Sendable {
    public var angleRadians: Float = 45.0 * (.pi / 180.0)
    public var depth: Float = 0.9
    public var ambient: Float = 0.35
    public var mixAmount: Float = 1.0
    public var metallic: UInt32 = 0
    public var _pad0: UInt32 = 0
    public var _pad1: UInt32 = 0
    public var _pad2: UInt32 = 0

    public init() {}
}

/// #44 Tilt-Shift Miniature Blur (32 bytes)
public struct TiltShiftBlurUniforms: Sendable {
    public var focusCenter: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var focusWidth: Float = 0.28
    public var angleRadians: Float = 0.0
    public var blurStrength: Float = 0.65
    public var saturationBoost: Float = 1.35
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #45 Bokeh Blur (32 bytes)
public struct BokehBlurUniforms: Sendable {
    public var radius: Float = 0.4
    public var highlightBoost: Float = 1.2
    public var threshold: Float = 0.65
    public var mixAmount: Float = 1.0
    public var apertureBlades: UInt32 = 6
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #46 Hyper Kaleido Tunnel (32 bytes)
public struct KaleidoTunnelUniforms: Sendable {
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var zoomSpeed: Float = 1.5
    public var twist: Float = 0.8
    public var depthFog: Float = 0.45
    public var timeSeconds: Float = 0.0
    public var segments: UInt32 = 8
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #47 Laser Scan & Cyber Grid (48 bytes)
public struct LaserScanSweepUniforms: Sendable {
    public var laserColor: SIMD4<Float> = SIMD4<Float>(0, 0.94, 1, 1)
    public var mode: UInt32 = 0
    public var speed: Float = 1.25
    public var lineWidth: Float = 0.018
    public var glowIntensity: Float = 1.6
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0

    public init() {}
}

/// #48 Rain Glass & Condensation (32 bytes)
public struct RainGlassUniforms: Sendable {
    public var dropDensity: Float = 1.0
    public var dropSize: Float = 1.0
    public var streakSpeed: Float = 1.0
    public var refraction: Float = 0.65
    public var fogBlur: Float = 0.45
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #49 Anime / Cartoon Cel Shader (48 bytes)
public struct CartoonCelUniforms: Sendable {
    public var outlineColor: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 1)
    public var colorBands: UInt32 = 5
    public var outlineThreshold: Float = 0.22
    public var outlineThickness: Float = 1.5
    public var saturationBoost: Float = 1.3
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0
    public var _pad2: Float = 0.0

    public init() {}
}

/// #50 Chromatic Ghost Echo (64 bytes)
public struct GhostColorEchoUniforms: Sendable {
    public var tintStart: SIMD4<Float> = SIMD4<Float>(1.0, 0.12, 0.68, 1.0)
    public var tintEnd: SIMD4<Float> = SIMD4<Float>(0.0, 0.94, 1.0, 1.0)
    public var offset: SIMD2<Float> = SIMD2<Float>(0.035, 0.015)
    public var decay: Float = 0.72
    public var mixAmount: Float = 1.0
    public var echoLayers: UInt32 = 4
    public var _pad0: UInt32 = 0
    public var _pad1: UInt32 = 0
    public var _pad2: UInt32 = 0

    public init() {}
}
