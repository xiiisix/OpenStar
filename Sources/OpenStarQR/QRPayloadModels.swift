import Foundation
import OpenStarCore

public enum QRPresetKind: String, Sendable, Codable, Hashable, CaseIterable {
    case multiLayer
    case effectChain
    case customGraph
    case singleEffect
    case velocityCurve
    case textStyle
    case colorGrade

    public var displayBadge: String {
        switch self {
        case .multiLayer: return "MULTI-LAYER"
        case .effectChain: return "EFFECT CHAIN"
        case .customGraph: return "BEZIER GRAPH"
        case .singleEffect: return "EFFECT"
        case .velocityCurve: return "VELOCITY"
        case .textStyle: return "3D TEXT"
        case .colorGrade: return "COLOR GRADE"
        }
    }
}

public struct QRPresetSummaryMetadata: Sendable, Codable, Hashable {
    public var layerCount: Int
    public var effectCount: Int
    public var keyframeCount: Int

    enum CodingKeys: String, CodingKey {
        case layerCount = "l"
        case effectCount = "e"
        case keyframeCount = "k"
    }

    public init(layerCount: Int = 0, effectCount: Int = 0, keyframeCount: Int = 0) {
        self.layerCount = layerCount
        self.effectCount = effectCount
        self.keyframeCount = keyframeCount
    }
}

public enum QRPresetBody: Sendable, Codable, Hashable {
    case multiLayer(MultiLayerComposition)
    case effectChain([EffectInstance])
    case customGraph(GraphPreset)
    case singleEffect(EffectInstance)
    case velocityCurve(VelocityCurve)
    case textStyle(TypographySpec)
    case colorGrade([EffectInstance])
}

/// Shareable OpenStar QR Preset envelope with compact JSON keys for dense LZFSE QR codes.
public struct OpenStarQRPreset: Sendable, Codable, Hashable {
    public var schemaVersion: OpenStarSchemaVersion
    public var kind: QRPresetKind
    public var name: String
    public var author: String
    public var createdAtUnix: Int64
    public var body: QRPresetBody
    public var metadata: QRPresetSummaryMetadata

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "v"
        case kind = "k"
        case name = "n"
        case author = "a"
        case createdAtUnix = "d"
        case body = "b"
        case metadata = "m"
    }

    public init(
        schemaVersion: OpenStarSchemaVersion = .current,
        kind: QRPresetKind,
        name: String,
        author: String = "OpenStar Creator",
        createdAtUnix: Int64 = Int64(Date().timeIntervalSince1970),
        body: QRPresetBody,
        metadata: QRPresetSummaryMetadata
    ) {
        self.schemaVersion = schemaVersion
        self.kind = kind
        self.name = name
        self.author = author
        self.createdAtUnix = createdAtUnix
        self.body = body
        self.metadata = metadata
    }

    // MARK: - Convenience Factories

    public static func multiLayer(
        name: String,
        author: String = "OpenStar Creator",
        composition: MultiLayerComposition
    ) -> OpenStarQRPreset {
        let effectCount = composition.layers.reduce(0) { $0 + $1.effects.count }
        let keyframeCount = composition.layers.reduce(0) { sum, layer in
            sum + countLayerKeyframes(layer)
        }
        return OpenStarQRPreset(
            kind: .multiLayer,
            name: name,
            author: author,
            body: .multiLayer(composition),
            metadata: QRPresetSummaryMetadata(
                layerCount: composition.layers.count,
                effectCount: effectCount,
                keyframeCount: keyframeCount
            )
        )
    }

    public static func effectChain(
        name: String,
        author: String = "OpenStar Creator",
        effects: [EffectInstance]
    ) -> OpenStarQRPreset {
        let kfCount = effects.reduce(0) { $0 + countEffectKeyframes($1) }
        return OpenStarQRPreset(
            kind: .effectChain,
            name: name,
            author: author,
            body: .effectChain(effects),
            metadata: QRPresetSummaryMetadata(
                layerCount: 1,
                effectCount: effects.count,
                keyframeCount: kfCount
            )
        )
    }

    public static func customGraph(
        author: String = "OpenStar Creator",
        preset: GraphPreset
    ) -> OpenStarQRPreset {
        OpenStarQRPreset(
            kind: .customGraph,
            name: preset.name,
            author: author,
            body: .customGraph(preset),
            metadata: QRPresetSummaryMetadata(layerCount: 0, effectCount: 0, keyframeCount: 2)
        )
    }

    public static func singleEffect(
        name: String,
        author: String = "OpenStar Creator",
        effect: EffectInstance
    ) -> OpenStarQRPreset {
        OpenStarQRPreset(
            kind: .singleEffect,
            name: name,
            author: author,
            body: .singleEffect(effect),
            metadata: QRPresetSummaryMetadata(
                layerCount: 1,
                effectCount: 1,
                keyframeCount: countEffectKeyframes(effect)
            )
        )
    }

    public static func velocityCurve(
        name: String,
        author: String = "OpenStar Creator",
        curve: VelocityCurve
    ) -> OpenStarQRPreset {
        OpenStarQRPreset(
            kind: .velocityCurve,
            name: name,
            author: author,
            body: .velocityCurve(curve),
            metadata: QRPresetSummaryMetadata(
                layerCount: 1,
                effectCount: 0,
                keyframeCount: curve.points.count
            )
        )
    }

    public static func textStyle(
        name: String,
        author: String = "OpenStar Creator",
        typography: TypographySpec
    ) -> OpenStarQRPreset {
        let kfCount = typography.fontSize.keyframes.count
            + typography.letterKerning.keyframes.count
            + typography.arcCurvature.keyframes.count
        return OpenStarQRPreset(
            kind: .textStyle,
            name: name,
            author: author,
            body: .textStyle(typography),
            metadata: QRPresetSummaryMetadata(layerCount: 1, effectCount: 0, keyframeCount: kfCount)
        )
    }

    private static func countEffectKeyframes(_ effect: EffectInstance) -> Int {
        effect.mix.keyframes.count
            + effect.parameters.values.reduce(0) { $0 + $1.keyframes.count }
    }

    private static func countLayerKeyframes(_ layer: Layer) -> Int {
        let t = layer.transform
        let transformCount =
            t.positionX.keyframes.count
            + t.positionY.keyframes.count
            + t.positionZ.keyframes.count
            + t.scaleX.keyframes.count
            + t.scaleY.keyframes.count
            + t.rotationX.keyframes.count
            + t.rotationY.keyframes.count
            + t.rotationZ.keyframes.count
            + t.skewX.keyframes.count
            + t.skewY.keyframes.count
            + t.anchorPoint.keyframes.count
        let fxCount = layer.effects.reduce(0) { $0 + countEffectKeyframes($1) }
        return transformCount + layer.opacity.keyframes.count + layer.crop.keyframes.count + fxCount
    }
}
