import Foundation
import simd

// MARK: - Byte-Exact 16-Byte Aligned Uniform Structs for Phase 6 Vision & Masking (Zero SIMD3)

/// 48 bytes — matches `ShapeMaskUniforms` in `OpenStarVisionTypes.h`.
public struct ShapeMaskUniforms: Sendable {
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var scale: SIMD2<Float> = SIMD2<Float>(0.7, 0.7)
    public var shapeKind: UInt32 = 0
    public var rotationRadians: Float = 0.0
    public var feather: Float = 0.02
    public var expansion: Float = 0.0
    public var paramA: Float = 0.0
    public var paramB: Float = 0.5
    public var aspectRatio: Float = 1.0
    public var inverted: UInt32 = 0

    public init() {}
}

/// 48 bytes — matches `MaskRefineUniforms` in `OpenStarVisionTypes.h`.
public struct MaskRefineUniforms: Sendable {
    public var neonOutlineColor: SIMD4<Float> = SIMD4<Float>(0, 0.94, 1, 1)
    public var texelSize: SIMD2<Float> = SIMD2<Float>(1.0 / 1920.0, 1.0 / 1080.0)
    public var choke: Float = 0.0
    public var feather: Float = 0.02
    public var neonOutlineWidth: Float = 0.015
    public var neonOutlineGlowRadius: Float = 0.35
    public var inverted: UInt32 = 0
    public var neonOutlineEnabled: UInt32 = 0

    public init() {}
}

/// 16 bytes — matches `MaskCombineUniforms` in `OpenStarVisionTypes.h`.
public struct MaskCombineUniforms: Sendable {
    public var mode: UInt32 = 0
    public var opacity: Float = 1.0
    public var isFirstMask: UInt32 = 1
    public var _pad0: Float = 0.0

    public init(mode: UInt32 = 0, opacity: Float = 1.0, isFirstMask: UInt32 = 1) {
        self.mode = mode
        self.opacity = opacity
        self.isFirstMask = isFirstMask
    }
}

/// 16 bytes — matches `MaskApplyUniforms` in `OpenStarVisionTypes.h`.
public struct MaskApplyUniforms: Sendable {
    public var neonIntensity: Float = 1.0
    public var hasNeonOverlay: UInt32 = 0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0

    public init(neonIntensity: Float = 1.0, hasNeonOverlay: UInt32 = 0) {
        self.neonIntensity = neonIntensity
        self.hasNeonOverlay = hasNeonOverlay
    }
}

/// 16 bytes — matches `TrackMatteUniforms` in `OpenStarVisionTypes.h`.
public struct TrackMatteUniforms: Sendable {
    public var mode: UInt32 = 0
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0
    public var _pad2: Float = 0.0

    public init(mode: UInt32 = 0) {
        self.mode = mode
    }
}
