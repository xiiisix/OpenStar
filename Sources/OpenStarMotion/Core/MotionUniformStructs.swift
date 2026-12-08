import Foundation
import simd

// MARK: - Byte-Exact Uniform Structs for Optical Flow & Clip Transitions (16-byte aligned, zero SIMD3)

/// 16 bytes — matches `FrameBlendUniforms` in `OpenStarMotionTypes.h`.
public struct FrameBlendUniforms: Sendable {
    public var alpha: Float = 0.5
    public var _pad0: Float = 0.0
    public var _pad1: Float = 0.0
    public var _pad2: Float = 0.0

    public init(alpha: Float = 0.5) {
        self.alpha = alpha
    }
}

/// 32 bytes — matches `OpticalFlowWarpUniforms` in `OpenStarMotionTypes.h`.
public struct OpticalFlowWarpUniforms: Sendable {
    public var alpha: Float = 0.5
    public var flowScale: Float = 1.0
    public var occlusionThreshold: Float = 2.5
    public var hasBackwardFlow: UInt32 = 1
    public var invTextureSize: SIMD2<Float> = SIMD2<Float>(1.0 / 1920.0, 1.0 / 1080.0)
    public var flowSignY: Float = 1.0
    public var _pad0: Float = 0.0

    public init() {}
}

/// 48 bytes — matches `ClipTransitionUniforms` in `OpenStarMotionTypes.h`.
public struct ClipTransitionUniforms: Sendable {
    public var flashColor: SIMD4<Float> = SIMD4<Float>(1.0, 1.0, 1.0, 1.0)
    public var kind: UInt32 = 0
    public var progress: Float = 0.0
    public var rawProgress: Float = 0.0
    public var angleRadians: Float = 0.0
    public var aspectRatio: Float = 1.0
    public var feather: Float = 0.06
    public var flag: UInt32 = 0
    public var blurStrength: Float = 0.5

    public init() {}
}
