@preconcurrency import CoreVideo
import Foundation
import Metal
import OpenStarCore
import OpenStarMetal
import OpenStarVision

/// High-level studio coordinator connecting `OpenStarVision` (AI Rotoscope, Shape SDFs,
/// Bezier Pen masks, Track Mattes, and `VNTrackObjectRequest` planar tracking) cleanly onto
/// `MultiLayerComposition` layers.
public final class MaskAndTrackingCoordinator: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack

    public init(renderStack: OpenStarRenderStack) {
        self.renderStack = renderStack
    }

    /// Attaches an AI Rotoscope (`VNGeneratePersonSegmentationRequest`) mask with optional
    /// neon silhouette outline onto `layerID`.
    @discardableResult
    public func attachAIRotoscopeMask(
        to layerID: LayerID,
        in composition: inout MultiLayerComposition,
        quality: AIRotoscopeQuality = .accurate,
        neonOutlineColor: ColorRGBA? = nil,
        outlineWidth: Double = 0.015,
        inverted: Bool = false
    ) throws -> LayerMask {
        guard let idx = composition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        let config = AIRotoscopeMaskConfig(
            isEnabled: true,
            quality: quality,
            inverted: inverted,
            neonOutlineEnabled: neonOutlineColor != nil,
            neonOutlineWidth: AnimatableProperty(baseValue: outlineWidth),
            neonOutlineColor: AnimatableProperty(baseValue: neonOutlineColor ?? .neonCyan)
        )
        let mask = LayerMask(name: "AI Rotoscope", kind: .aiRotoscope(config))
        composition.layers[idx].masks.append(mask)
        return mask
    }

    /// Attaches one of OpenStar's 8 GPU SDF shape / wipe masks onto `layerID`.
    @discardableResult
    public func attachShapeMask(
        to layerID: LayerID,
        in composition: inout MultiLayerComposition,
        kind: ShapeMaskKind = .circle,
        feather: Double = 0.02,
        inverted: Bool = false
    ) throws -> LayerMask {
        guard let idx = composition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        let config = ShapeMaskConfig(
            kind: kind,
            feather: AnimatableProperty(baseValue: feather),
            inverted: inverted
        )
        let mask = LayerMask(name: "Shape Mask", kind: .shape(config))
        composition.layers[idx].masks.append(mask)
        return mask
    }

    /// Attaches an editable/keyframeable Cubic Bezier Pen mask path onto `layerID`.
    @discardableResult
    public func attachBezierPenMask(
        to layerID: LayerID,
        in composition: inout MultiLayerComposition,
        path: BezierPenPathSnapshot,
        feather: Double = 0.01,
        inverted: Bool = false
    ) throws -> LayerMask {
        guard let idx = composition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        let config = BezierPenMaskConfig(
            path: AnimatableProperty(baseValue: path),
            feather: AnimatableProperty(baseValue: feather),
            inverted: inverted
        )
        let mask = LayerMask(name: "Pen Mask", kind: .bezierPen(config))
        composition.layers[idx].masks.append(mask)
        return mask
    }

    /// Configures a layer's Track Matte (`Alpha`, `Alpha Inverted`, `Luma`, `Luma Inverted`).
    public func setTrackMatte(
        _ spec: TrackMatteSpec,
        for layerID: LayerID,
        in composition: inout MultiLayerComposition
    ) throws {
        guard let idx = composition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        composition.layers[idx].trackMatte = spec
    }

    /// Bakes tracked planar `MotionTrackData` samples onto `layerID`'s `Transform3D` keyframes.
    public func bakeMotionTrack(
        _ track: MotionTrackData,
        onto layerID: LayerID,
        in composition: inout MultiLayerComposition,
        preserveExistingOffset: Bool = true
    ) throws {
        guard let idx = composition.layers.firstIndex(where: { $0.id == layerID }) else {
            throw OpenStarStudioError.missingActiveLayer
        }
        MotionTrackBaker.bakeTrack(
            track,
            onto: &composition.layers[idx],
            preserveExistingOffset: preserveExistingOffset
        )
    }

    /// Segments a `CVPixelBuffer` using `AIRotoscopeSegmenter` and returns a zero-copy `.r8Unorm` GPU mask texture.
    public func generateRotoscopeMaskTexture(
        for pixelBuffer: CVPixelBuffer,
        layerID: LayerID,
        frameIndex: Int64,
        quality: AIRotoscopeQuality = .accurate
    ) throws -> ZeroCopyTextureRef {
        try renderStack.rotoscopeSegmenter.segmentToTexture(
            layerID: layerID,
            frameIndex: frameIndex,
            pixelBuffer: pixelBuffer,
            quality: quality
        )
    }
}
