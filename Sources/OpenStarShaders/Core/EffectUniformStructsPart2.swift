import Foundation
import simd

// MARK: - Byte-Exact Uniform Structs for Effects #20 - #39 (Zero SIMD3/float3 fields)

/// Multi-pass Dual-Kawase helper (16 bytes)
public struct KawasePassUniforms: Sendable {
    public var texelSize: SIMD2<Float> = .zero
    public var offset: Float = 0.0
    public var threshold: Float = 0.55

    public init(texelSize: SIMD2<Float> = .zero, offset: Float = 0.0, threshold: Float = 0.55) {
        self.texelSize = texelSize
        self.offset = offset
        self.threshold = threshold
    }
}

/// #20 Dual-Kawase Glow / Bloom (48 bytes)
public struct DualKawaseGlowUniforms: Sendable {
    public var tintColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var threshold: Float = 0.55
    public var radius: Float = 0.45
    public var intensity: Float = 1.2
    public var mixAmount: Float = 1.0
    public var innerGlow: UInt32 = 0
    public var blendMode: UInt32 = 0
    public var _pad0: UInt32 = 0
    public var _pad1: UInt32 = 0

    public init() {}
}

/// #21 Volumetric Light Rays (48 bytes)
public struct VolumetricLightRaysUniforms: Sendable {
    public var rayColor: SIMD4<Float> = SIMD4<Float>(1.0, 0.92, 0.72, 1.0)
    public var source: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var rayLength: Float = 0.65
    public var brightness: Float = 1.4
    public var shimmer: Float = 0.25
    public var threshold: Float = 0.5
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #22 Lens Flare / Anamorphic Streak (48 bytes)
public struct LensFlareAnamorphicUniforms: Sendable {
    public var color: SIMD4<Float> = SIMD4<Float>(0, 0.94, 1, 1)
    public var source: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var intensity: Float = 1.1
    public var angleRadians: Float = 0.0
    public var threshold: Float = 0.72
    public var streakLength: Float = 0.55
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #23 RGB Split / Chromatic Aberration (32 bytes)
public struct RGBSplitChromaticUniforms: Sendable {
    public var mode: UInt32 = 1
    public var redOffset: Float = 0.015
    public var greenOffset: Float = 0.0
    public var blueOffset: Float = -0.015
    public var angleRadians: Float = 0.0
    public var mixAmount: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)

    public init() {}
}

/// #24 Prism / Spectral Dispersion (32 bytes)
public struct PrismSpectralUniforms: Sendable {
    public var dispersion: Float = 0.35
    public var edgeThreshold: Float = 0.2
    public var angleRadians: Float = 30.0 * (.pi / 180.0)
    public var mixAmount: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var samples: UInt32 = 8
    public var aspectRatio: Float = 1.0

    public init() {}
}

/// #25 Beat Flash / Exposure Strobe (32 bytes)
public struct BeatFlashStrobeUniforms: Sendable {
    public var flashColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var intensity: Float = 0.85
    public var decayCurve: Float = 3.5
    public var blendMode: UInt32 = 0
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #26 Color Grading Suite (64 bytes)
public struct ColorGradingSuiteUniforms: Sendable {
    public var exposure: Float = 0.0
    public var brightness: Float = 0.0
    public var contrast: Float = 1.0
    public var highlights: Float = 0.0
    public var shadows: Float = 0.0
    public var whites: Float = 0.0
    public var blacks: Float = 0.0
    public var saturation: Float = 1.0
    public var vibrance: Float = 0.0
    public var temperature: Float = 0.0
    public var tint: Float = 0.0
    public var hueShiftRadians: Float = 0.0
    public var gamma: Float = 1.0
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #27 Colorize / Duotone / Tritone / Gradient Map (64 bytes)
public struct ColorizeGradientMapUniforms: Sendable {
    public var shadowColor: SIMD4<Float> = SIMD4<Float>(0.06, 0.02, 0.18, 1.0)
    public var midtoneColor: SIMD4<Float> = SIMD4<Float>(1.0, 0.12, 0.68, 1.0)
    public var highlightColor: SIMD4<Float> = SIMD4<Float>(0.0, 0.94, 1.0, 1.0)
    public var mode: UInt32 = 1
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #28 Selective Color Isolation (32 bytes)
public struct SelectiveColorUniforms: Sendable {
    public var targetHueDegrees: Float = 330.0
    public var hueToleranceDegrees: Float = 28.0
    public var softness: Float = 0.25
    public var backgroundDesaturation: Float = 1.0
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0
    public var _pad2: Float = 0.0

    public init() {}
}

/// #29 Invert / Solarize / Posterize / Threshold (32 bytes)
public struct InvertSolarizePosterizeUniforms: Sendable {
    public var mode: UInt32 = 1
    public var posterizeLevels: UInt32 = 6
    public var solarizeThreshold: Float = 0.5
    public var inkThreshold: Float = 0.5
    public var softness: Float = 0.02
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #30 3D LUT Importer (.cube) (48 bytes)
public struct LUT3DUniforms: Sendable {
    public var domainMin: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 0)
    public var domainMax: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var intensity: Float = 1.0
    public var preGamma: Float = 1.0
    public var mixAmount: Float = 1.0
    public var lutSize: UInt32 = 17

    public init() {}
}

/// #31 VHS / Analog Tape (48 bytes)
public struct VHSAnalogTapeUniforms: Sendable {
    public var scanlineIntensity: Float = 0.35
    public var trackingDistortion: Float = 0.25
    public var trackingPosition: Float = 0.82
    public var chromaBleed: Float = 0.45
    public var tapeJitter: Float = 0.2
    public var staticSnow: Float = 0.15
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var showOSD: UInt32 = 1
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #32 CRT Television / Arcade Monitor (32 bytes)
public struct CRTMonitorUniforms: Sendable {
    public var curvature: Float = 0.35
    public var phosphorGrille: Float = 0.5
    public var scanlines: Float = 0.45
    public var vignette: Float = 0.4
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #33 Digital Glitch / Datamosh Block Shift (48 bytes)
public struct DigitalGlitchUniforms: Sendable {
    public var sliceDisplacement: Float = 0.4
    public var macroblockCorruption: Float = 0.3
    public var channelDesync: Float = 0.35
    public var speed: Float = 10.0
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var seed: UInt32 = 77
    public var historyCount: UInt32 = 1
    public var currentSlice: UInt32 = 0
    public var ringCapacity: UInt32 = 32
    public var _pad0: UInt32 = 0
    public var _pad1: UInt32 = 0

    public init() {}
}

/// #34 Pixelate / Mosaic & Hexagonal Grid (32 bytes)
public struct PixelateMosaicHexUniforms: Sendable {
    public var gridShape: UInt32 = 0
    public var blockSize: Float = 24.0
    public var sharpness: Float = 0.85
    public var mixAmount: Float = 1.0
    public var textureSize: SIMD2<Float> = SIMD2<Float>(1080, 1920)
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #35 Halftone / Comic Dots / Crosshatch (48 bytes)
public struct HalftoneComicUniforms: Sendable {
    public var paperColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var textureSize: SIMD2<Float> = SIMD2<Float>(1080, 1920)
    public var style: UInt32 = 0
    public var dotSize: Float = 10.0
    public var angleRadians: Float = 45.0 * (.pi / 180.0)
    public var inkContrast: Float = 1.25
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0

    public init() {}
}

/// #36 Neon Edge Detect / Glowing Outlines (48 bytes)
public struct NeonEdgeDetectUniforms: Sendable {
    public var neonColor: SIMD4<Float> = SIMD4<Float>(0, 0.94, 1, 1)
    public var texelSize: SIMD2<Float> = .zero
    public var edgeThreshold: Float = 0.18
    public var glowRadius: Float = 0.45
    public var bgOpacity: Float = 0.15
    public var mixAmount: Float = 1.0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init() {}
}

/// #37 Film Grain / Dust & Scratches (32 bytes)
public struct FilmGrainDustUniforms: Sendable {
    public var is16mm: UInt32 = 0
    public var seed: UInt32 = 101
    public var grainAmount: Float = 0.3
    public var scratchDensity: Float = 0.2
    public var dustAmount: Float = 0.15
    public var gateWeave: Float = 0.1
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0

    public init() {}
}

/// #38 Vignette & Border Frame (64 bytes)
public struct VignetteBorderUniforms: Sendable {
    public var vignetteColor: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 1)
    public var borderColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var shape: UInt32 = 0
    public var size: Float = 0.75
    public var roundness: Float = 0.5
    public var feather: Float = 0.4
    public var borderWidth: Float = 0.0
    public var mixAmount: Float = 1.0
    public var aspectRatio: Float = 1.0
    public var _pad0: Float = 0.0

    public init() {}
}

/// #39 Sparkle / Glitter / Starburst Compute Kernel (48 bytes)
public struct SparkleGlitterUniforms: Sendable {
    public var tintColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var threshold: Float = 0.78
    public var rayLength: Float = 0.14
    public var intensity: Float = 1.1
    public var twinkleSpeed: Float = 2.5
    public var timeSeconds: Float = 0.0
    public var mixAmount: Float = 1.0
    public var sixPoint: UInt32 = 0
    public var aspectRatio: Float = 1.0

    public init() {}
}
