import Foundation
import simd
import OpenStarCore

// MARK: - Byte-Exact GPU Uniform Structs (Zero SIMD3/float3 fields)

/// Matches MSL `BackgroundUniforms` (224 bytes).
public struct BackgroundUniforms: Sendable {
    public var mode: UInt32 = 0
    public var gradientKind: UInt32 = 0
    public var stopCount: UInt32 = 0
    public var blurRadius: Float = 24.0
    public var angleRadians: Float = 0.0
    public var checkerSize: Float = 16.0
    public var viewportAspect: Float = 9.0 / 16.0
    public var _pad0: Float = 0.0
    public var solidColor: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 1)
    public var gradientCenter: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var _pad1: SIMD2<Float> = .zero
    public var stopColors: (
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
        SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>
    ) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    public var stopPositions: (SIMD4<Float>, SIMD4<Float>) = (.zero, .zero)

    public init() {}

    public mutating func setStop(index: Int, color: ColorRGBA, position: Double) {
        let vec = color.simd4
        let pos = Float(position)
        switch index {
        case 0: stopColors.0 = vec; stopPositions.0.x = pos
        case 1: stopColors.1 = vec; stopPositions.0.y = pos
        case 2: stopColors.2 = vec; stopPositions.0.z = pos
        case 3: stopColors.3 = vec; stopPositions.0.w = pos
        case 4: stopColors.4 = vec; stopPositions.1.x = pos
        case 5: stopColors.5 = vec; stopPositions.1.y = pos
        case 6: stopColors.6 = vec; stopPositions.1.z = pos
        case 7: stopColors.7 = vec; stopPositions.1.w = pos
        default: break
        }
    }
}

/// Matches MSL `GeneratorUniforms` (96 bytes).
public struct GeneratorUniforms: Sendable {
    public var generatorKind: UInt32 = 0
    public var shapeKind: UInt32 = 0
    public var gradientKind: UInt32 = 0
    public var octaves: UInt32 = 4
    public var paramA: Float = 0.0
    public var paramB: Float = 0.5
    public var strokeWidth: Float = 0.0
    public var evolution: Float = 0.0
    public var angleRadians: Float = 0.0
    public var aspectRatio: Float = 1.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var colorA: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    public var colorB: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 1)
    public var strokeColor: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 0)

    public init() {}
}

/// Matches MSL `LayerVertexUniforms` (96 bytes).
public struct LayerVertexUniforms: Sendable {
    public var mvpMatrix: simd_float4x4 = matrix_identity_float4x4
    public var cropRect: SIMD4<Float> = .zero
    public var halfExtent: SIMD2<Float> = SIMD2<Float>(1.0, 1.0)
    public var layerAspect: Float = 1.0
    public var viewportAspect: Float = 1.0

    public init(
        mvpMatrix: simd_float4x4 = matrix_identity_float4x4,
        cropRect: SIMD4<Float> = .zero,
        halfExtent: SIMD2<Float> = SIMD2<Float>(1.0, 1.0),
        layerAspect: Float = 1.0,
        viewportAspect: Float = 1.0
    ) {
        self.mvpMatrix = mvpMatrix
        self.cropRect = cropRect
        self.halfExtent = halfExtent
        self.layerAspect = layerAspect
        self.viewportAspect = viewportAspect
    }
}

/// Matches MSL `LayerFragmentUniforms` (64 bytes).
public struct LayerFragmentUniforms: Sendable {
    public var cropRect: SIMD4<Float> = .zero
    public var keyColor: SIMD4<Float> = SIMD4<Float>(0, 1, 0, 1)
    public var keyParams: SIMD4<Float> = .zero
    public var opacity: Float = 1.0
    public var keyMode: UInt32 = 0
    public var invertLuma: UInt32 = 0
    public var inputIsPremultiplied: UInt32 = 0

    public init(
        cropRect: SIMD4<Float> = .zero,
        keyColor: SIMD4<Float> = SIMD4<Float>(0, 1, 0, 1),
        keyParams: SIMD4<Float> = .zero,
        opacity: Float = 1.0,
        keyMode: UInt32 = 0,
        invertLuma: UInt32 = 0,
        inputIsPremultiplied: UInt32 = 0
    ) {
        self.cropRect = cropRect
        self.keyColor = keyColor
        self.keyParams = keyParams
        self.opacity = opacity
        self.keyMode = keyMode
        self.invertLuma = invertLuma
        self.inputIsPremultiplied = inputIsPremultiplied
    }
}

/// Matches MSL `BlendCompositeUniforms` (16 bytes).
public struct BlendCompositeUniforms: Sendable {
    public var blendModeIndex: UInt32 = 0
    public var opacity: Float = 1.0
    public var dissolveSeed: Float = 0.0
    public var _pad0: Float = 0.0

    public init(blendModeIndex: UInt32 = 0, opacity: Float = 1.0, dissolveSeed: Float = 0.0) {
        self.blendModeIndex = blendModeIndex
        self.opacity = opacity
        self.dissolveSeed = dissolveSeed
    }
}

/// Matches MSL `NV12ConversionUniforms` (16 bytes).
public struct NV12ConversionUniforms: Sendable {
    public var isFullRange: UInt32
    public var _pad0: UInt32 = 0
    public var _pad1: UInt32 = 0
    public var _pad2: UInt32 = 0

    public init(isFullRange: Bool) {
        self.isFullRange = isFullRange ? 1 : 0
    }
}

public extension ColorRGBA {
    var simd4: SIMD4<Float> {
        SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
    }
}

public extension BlendMode {
    /// Stable integer index matching `BlendModes.metal` switch cases (`0...25`).
    var metalIndex: UInt32 {
        switch self {
        case .normal: return 0
        case .dissolve: return 1
        case .darken: return 2
        case .multiply: return 3
        case .colorBurn: return 4
        case .linearBurn: return 5
        case .lighten: return 6
        case .screen: return 7
        case .colorDodge: return 8
        case .linearDodgeAdd: return 9
        case .overlay: return 10
        case .softLight: return 11
        case .hardLight: return 12
        case .vividLight: return 13
        case .linearLight: return 14
        case .pinLight: return 15
        case .difference: return 16
        case .exclusion: return 17
        case .subtract: return 18
        case .divide: return 19
        case .hue: return 20
        case .saturation: return 21
        case .color: return 22
        case .luminosity: return 23
        case .chromaKey: return 24
        case .lumaKey: return 25
        }
    }
}
