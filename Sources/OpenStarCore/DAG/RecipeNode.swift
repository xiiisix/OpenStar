import Foundation

public enum BakeState: String, Sendable, Codable, Hashable {
    case unbaked
    case fresh
    case stale
}

/// All node operations representable inside a non-destructive `.openstar` `BakeRecipe` DAG.
public enum RecipeNodeKind: Sendable, Codable, Hashable {
    case mediaSource(
        assetID: AssetID,
        sourceRange: MediaTimeRange,
        slipOffset: MediaTime
    )
    case cameraCapture(
        assetID: AssetID,
        captureSpeed: Double,
        isStopMotion: Bool
    )
    case trimSlipTransform(
        inputNodeID: RecipeNodeID,
        trimRange: MediaTimeRange,
        slipOffset: MediaTime,
        transform: Transform3D,
        crop: CropInsets
    )
    case effectChain(
        inputNodeID: RecipeNodeID,
        effects: [EffectInstance]
    )
    case multiLayerComposite(
        composition: MultiLayerComposition
    )
    case mergeClips(
        inputNodeIDs: [RecipeNodeID],
        transitions: [ClipTransition?]
    )
    case timeRemap(
        inputNodeID: RecipeNodeID,
        velocityCurve: VelocityCurve
    )
    case reversePingPong(
        inputNodeID: RecipeNodeID,
        mode: PlaybackDirectionMode,
        loops: Int
    )
    case freezeFrame(
        inputNodeID: RecipeNodeID,
        spec: FreezeFrameSpec
    )
    case audioMix(
        videoInputNodeID: RecipeNodeID,
        audioTracks: [AudioTrack],
        mixer: AudioMixerSettings
    )
    case bakedProxy(
        sourceRecipeID: RecipeID,
        bakedAssetID: AssetID?
    )

    public var referencedNodeIDs: [RecipeNodeID] {
        switch self {
        case .mediaSource, .cameraCapture, .multiLayerComposite, .bakedProxy:
            return []
        case .trimSlipTransform(let inputID, _, _, _, _):
            return [inputID]
        case .effectChain(let inputID, _):
            return [inputID]
        case .mergeClips(let inputIDs, _):
            return inputIDs
        case .timeRemap(let inputID, _):
            return [inputID]
        case .reversePingPong(let inputID, _, _):
            return [inputID]
        case .freezeFrame(let inputID, _):
            return [inputID]
        case .audioMix(let videoInputID, _, _):
            return [videoInputID]
        }
    }

    public var referencedAssetIDs: [AssetID] {
        switch self {
        case .mediaSource(let assetID, _, _):
            return [assetID]
        case .cameraCapture(let assetID, _, _):
            return [assetID]
        case .multiLayerComposite(let composition):
            var assets: [AssetID] = []
            for layer in composition.layers {
                switch layer.kind {
                case .video(let assetID, _), .photo(let assetID):
                    assets.append(assetID)
                case .text3D(let spec):
                    if let fontID = spec.customFontAssetID {
                        assets.append(fontID)
                    }
                case .liveCamera, .neonPaint, .generator, .adjustment, .nullController:
                    break
                }
                for effect in layer.effects {
                    assets.append(contentsOf: Self.extractLUTAssets(from: effect))
                }
            }
            return assets
        case .effectChain(_, let effects):
            return effects.flatMap { Self.extractLUTAssets(from: $0) }
        case .audioMix(_, let tracks, _):
            return tracks.flatMap { $0.clips.map(\.assetID) }
        case .bakedProxy(_, let bakedAssetID):
            return bakedAssetID.map { [$0] } ?? []
        case .trimSlipTransform, .mergeClips, .timeRemap, .reversePingPong, .freezeFrame:
            return []
        }
    }

    private static func extractLUTAssets(from effect: EffectInstance) -> [AssetID] {
        var result: [AssetID] = []
        for prop in effect.parameters.values {
            if case .lutReference(let assetID?) = prop.baseValue {
                result.append(assetID)
            }
        }
        return result
    }
}

public struct RecipeNode: Sendable, Codable, Hashable {
    public var id: RecipeNodeID
    public var label: String
    public var kind: RecipeNodeKind

    public init(
        id: RecipeNodeID = RecipeNodeID(),
        label: String,
        kind: RecipeNodeKind
    ) {
        self.id = id
        self.label = label
        self.kind = kind
    }

    public var referencedNodeIDs: [RecipeNodeID] {
        kind.referencedNodeIDs
    }
}
