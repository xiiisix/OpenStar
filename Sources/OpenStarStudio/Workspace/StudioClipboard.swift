import Foundation
import OpenStarCore

/// In-app power-editing clipboard for copying & pasting Bezier curves, Effect Chains,
/// 3D Layer Transforms, Masks, and Typography styles across layers and projects with
/// automatic fresh ID cloning so pasted items never collide.
public struct StudioClipboard: Sendable, Equatable {
    public var easingCurve: EasingKind?
    public var effectChain: [EffectInstance]?
    public var transform3D: Transform3D?
    public var masks: [LayerMask]?
    public var typographyStyle: TypographySpec?

    public init(
        easingCurve: EasingKind? = nil,
        effectChain: [EffectInstance]? = nil,
        transform3D: Transform3D? = nil,
        masks: [LayerMask]? = nil,
        typographyStyle: TypographySpec? = nil
    ) {
        self.easingCurve = easingCurve
        self.effectChain = effectChain
        self.transform3D = transform3D
        self.masks = masks
        self.typographyStyle = typographyStyle
    }

    public mutating func copyEffects(_ effects: [EffectInstance]) {
        effectChain = effects
    }

    /// Returns a deep copy of copied effects with freshly minted `EffectInstanceID`s.
    public func clonedEffectsForPaste() -> [EffectInstance] {
        guard let chain = effectChain else { return [] }
        return chain.map { fx in
            var copy = fx
            copy.id = EffectInstanceID()
            return copy
        }
    }

    public mutating func copyMasks(_ layerMasks: [LayerMask]) {
        masks = layerMasks
    }

    /// Returns a deep copy of copied masks with freshly minted `MaskID`s.
    public func clonedMasksForPaste() -> [LayerMask] {
        guard let saved = masks else { return [] }
        return saved.map { mask in
            var copy = mask
            copy.id = MaskID()
            return copy
        }
    }

    /// Clones an entire `Layer` with fresh `LayerID`, `EffectInstanceID`s, `MaskID`s, and incremented `zIndex`.
    public static func duplicateLayer(_ layer: Layer, nextZIndex: Int) -> Layer {
        var copy = layer
        copy.id = LayerID()
        copy.name = "\(layer.name) Copy"
        copy.zIndex = nextZIndex
        copy.effects = layer.effects.map { fx in
            var fxCopy = fx
            fxCopy.id = EffectInstanceID()
            return fxCopy
        }
        copy.masks = layer.masks.map { m in
            var mCopy = m
            mCopy.id = MaskID()
            return mCopy
        }
        return copy
    }
}
