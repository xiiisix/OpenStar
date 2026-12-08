import Foundation

public enum EffectCategory: String, Sendable, Codable, Hashable, CaseIterable {
    case motionTileShake3D = "Motion, Tile, Shake & 3D"
    case warpsLiquifyOptical = "Warps, Liquify & Optical"
    case glowLightColor = "Glow, Light, Rays & Color"
    case glitchRetroStylize = "Glitch, Retro, VHS & Stylize"
}

/// Canonical identifiers for all 50 atomic Metal GPU shaders.
public enum EffectIdentifier: String, Sendable, Codable, Hashable, CaseIterable {
    // Category 1: Motion, Tile, Shake & 3D Geometry (#1-#10)
    case motionTile
    case cameraShake
    case twitchJitter
    case directionalRadialBlur
    case spinSwirlTransition
    case cube3D
    case flipPageCurl3D
    case splitScreenGrid
    case echoGhostTrail
    case slitScanTimeDisplacement

    // Category 2: Warps, Liquify & Optical Distortions (#11-#19)
    case waveWarp
    case ripple
    case turbulentDisplace
    case pinchBulgeTwirl
    case fisheyeLens
    case perspectiveCornerPin
    case liquifyMesh
    case mirrorKaleidoscope
    case spherizeCylinderWrap

    // Category 3: Glow, Light, Rays & Color Grading (#20-#30)
    case dualKawaseGlow
    case volumetricLightRays
    case lensFlareAnamorphic
    case rgbSplitChromatic
    case prismSpectral
    case beatFlashStrobe
    case colorGradingSuite
    case colorizeDuotoneTritone
    case selectiveColorIsolation
    case invertSolarizePosterize
    case lut3DImporter

    // Category 4: Glitch, Retro, VHS & Stylize (#31-#39)
    case vhsAnalogTape
    case crtMonitor
    case digitalGlitchDatamosh
    case pixelateMosaicHex
    case halftoneComicCrosshatch
    case neonEdgeDetect
    case filmGrainDust
    case vignetteBorder
    case sparkleGlitterStarburst

    // Category 5 / Extended Atomic Shaders (#40-#50)
    case kuwaharaOilPaint
    case thermalInfrared
    case pencilSketchCharcoal
    case embossMetallicRelief
    case tiltShiftMiniature
    case bokehBlur
    case kaleidoTunnel
    case laserScanSweep
    case rainGlassCondensation
    case cartoonCelShader
    case ghostColorEcho
}

public enum EffectRenderPipelineKind: String, Sendable, Codable, Hashable {
    case singlePassFragment
    case singlePassCompute
    case multiPassPyramid
    case temporalHistoryBuffer
    case geometry3DPass
    case meshDeformation
    case lut3DLookup
}

/// Protocol defining a self-describing OpenStar Metal effect whose typed uniforms
/// drive UI generation, keyframe graphs, shader parameter packing, and QR serialization.
public protocol OpenStarEffectDescriptor: Sendable {
    var identifier: EffectIdentifier { get }
    var number: Int { get }
    var displayName: String { get }
    var category: EffectCategory { get }
    var shaderFunctionName: String { get }
    var pipelineKind: EffectRenderPipelineKind { get }
    var requiresTemporalFrames: Int { get }
    var parameters: [EffectParameterDescriptor] { get }
}

public struct ConcreteEffectDescriptor: OpenStarEffectDescriptor, Codable, Hashable {
    public var identifier: EffectIdentifier
    public var number: Int
    public var displayName: String
    public var category: EffectCategory
    public var shaderFunctionName: String
    public var pipelineKind: EffectRenderPipelineKind
    public var requiresTemporalFrames: Int
    public var parameters: [EffectParameterDescriptor]

    public init(
        identifier: EffectIdentifier,
        number: Int,
        displayName: String,
        category: EffectCategory,
        shaderFunctionName: String,
        pipelineKind: EffectRenderPipelineKind,
        requiresTemporalFrames: Int = 0,
        parameters: [EffectParameterDescriptor]
    ) {
        self.identifier = identifier
        self.number = number
        self.displayName = displayName
        self.category = category
        self.shaderFunctionName = shaderFunctionName
        self.pipelineKind = pipelineKind
        self.requiresTemporalFrames = requiresTemporalFrames
        self.parameters = parameters
    }
}

/// Compact displacement grid backing interactive touch-warping for Effect #17 (`liquifyMesh`).
public struct LiquifyMeshDisplacement: Sendable, Codable, Hashable {
    public var columns: Int
    public var rows: Int
    /// Row-major `(dx, dy)` normalized displacement offsets (`columns * rows` elements).
    public var deltas: [Vector2D]

    public init(columns: Int = 16, rows: Int = 16, deltas: [Vector2D]? = nil) {
        let cols = max(2, columns)
        let rws = max(2, rows)
        self.columns = cols
        self.rows = rws
        if let deltas, deltas.count == cols * rws {
            self.deltas = deltas
        } else {
            self.deltas = Array(repeating: .zero, count: cols * rws)
        }
    }
}

/// Live parameterized instance of an `OpenStarEffectDescriptor` attached to a layer, clip, or adjustment layer.
public struct EffectInstance: Sendable, Codable, Hashable {
    public var id: EffectInstanceID
    public var effectID: EffectIdentifier
    public var isEnabled: Bool
    public var mix: AnimatableProperty<Double>
    public var parameters: [String: AnimatableProperty<EffectParameterValue>]
    /// Named auxiliary layers (e.g. `"front"`, `"back"`, `"left"`, `"right"`, `"top"`, `"bottom"` for 3D Cube; `"backface"` for 3D Flip).
    public var auxiliaryLayerBindings: [String: LayerID]
    public var liquifyMesh: LiquifyMeshDisplacement?

    public init(
        id: EffectInstanceID = EffectInstanceID(),
        effectID: EffectIdentifier,
        isEnabled: Bool = true,
        mix: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        parameters: [String: AnimatableProperty<EffectParameterValue>] = [:],
        auxiliaryLayerBindings: [String: LayerID] = [:],
        liquifyMesh: LiquifyMeshDisplacement? = nil
    ) {
        self.id = id
        self.effectID = effectID
        self.isEnabled = isEnabled
        self.mix = mix
        self.parameters = parameters
        self.auxiliaryLayerBindings = auxiliaryLayerBindings
        self.liquifyMesh = liquifyMesh
    }

    public init(
        id: EffectInstanceID = EffectInstanceID(),
        descriptor: ConcreteEffectDescriptor
    ) {
        var defaults: [String: AnimatableProperty<EffectParameterValue>] = [:]
        for param in descriptor.parameters {
            defaults[param.id] = AnimatableProperty(baseValue: param.defaultValue)
        }
        self.init(
            id: id,
            effectID: descriptor.identifier,
            isEnabled: true,
            mix: AnimatableProperty(baseValue: 1.0),
            parameters: defaults,
            auxiliaryLayerBindings: [:],
            liquifyMesh: descriptor.identifier == .liquifyMesh ? LiquifyMeshDisplacement() : nil
        )
    }

    public func validate(against descriptor: ConcreteEffectDescriptor) throws {
        guard descriptor.identifier == effectID else {
            throw OpenStarError.invalidEffectParameter(
                effectID: effectID,
                parameterID: "*",
                reason: "Descriptor mismatch (\(descriptor.identifier.rawValue))."
            )
        }
        for paramSpec in descriptor.parameters {
            guard let prop = parameters[paramSpec.id] else { continue }
            if !paramSpec.type.accepts(prop.baseValue) {
                throw OpenStarError.invalidEffectParameter(
                    effectID: effectID,
                    parameterID: paramSpec.id,
                    reason: "Base value out of range or wrong type."
                )
            }
            for keyframe in prop.keyframes where !paramSpec.type.accepts(keyframe.value) {
                throw OpenStarError.invalidEffectParameter(
                    effectID: effectID,
                    parameterID: paramSpec.id,
                    reason: "Keyframe value at \(keyframe.time.seconds)s out of range or wrong type."
                )
            }
        }
    }
}
