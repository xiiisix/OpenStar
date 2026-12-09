import Foundation
import Metal
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarMotion
import OpenStarQR
import OpenStarShaders
import OpenStarVision

public enum OpenStarStudioError: Error, Sendable, LocalizedError {
    case invalidExportDuration(Double)
    case exportWriterSetupFailed(String)
    case exportPixelBufferPoolUnavailable
    case exportFrameAppendFailed(String)
    case exportFinishFailed(String)
    case missingRecipeForClip(ClipID)
    case unsupportedMediaImport(String)
    case cameraUnavailable(CameraLensOption)
    case cameraConfigurationFailed(String)
    case missingActiveLayer

    public var errorDescription: String? {
        switch self {
        case .invalidExportDuration(let seconds):
            return "Export duration must be > 0 seconds (got \(seconds))."
        case .exportWriterSetupFailed(let reason):
            return "Failed to configure AVAssetWriter: \(reason)"
        case .exportPixelBufferPoolUnavailable:
            return "AVAssetWriterInputPixelBufferAdaptor returned no pixel buffer pool."
        case .exportFrameAppendFailed(let reason):
            return "Failed to append rendered frame to AVAssetWriter: \(reason)"
        case .exportFinishFailed(let reason):
            return "AVAssetWriter failed to finalize output: \(reason)"
        case .missingRecipeForClip(let id):
            return "Clip \(id.rawValue) has no backing BakeRecipe."
        case .unsupportedMediaImport(let path):
            return "Unable to import or probe media at '\(path)'."
        case .cameraUnavailable(let lens):
            return "No camera hardware available for lens '\(lens.rawValue)'."
        case .cameraConfigurationFailed(let reason):
            return "Camera capture configuration failed: \(reason)"
        case .missingActiveLayer:
            return "No active layer is currently selected."
        }
    }
}

/// Complete, zero-copy GPU + Audio + Vision render engine container uniting all OpenStar
/// subsystem pipelines (`OpenStarMetal`, `OpenStarShaders`, `OpenStarMotion`, `OpenStarVision`,
/// and `OpenStarAudio`) behind one thread-safe coordinator.
public final class OpenStarRenderStack: @unchecked Sendable {
    public let deviceContext: MetalDeviceContext
    public let textureCache: MetalTextureCache
    public let effectPipeline: OpenStarEffectPipeline
    public let transitionRenderer: MetalTransitionRenderer
    public let opticalFlowInterpolator: OpticalFlowInterpolator
    public let maskPipeline: MetalMaskPipeline
    public let rotoscopeSegmenter: AIRotoscopeSegmenter
    public let overlayRenderer: OverlayLayerRenderer
    public let compositor: MetalCompositorEngine
    public let audioMixer: MultiTrackAudioMixerEngine
    public let timelineEngine: TimelineEditEngine

    public init(
        device customDevice: (any MTLDevice)? = nil,
        fontResolver: (@Sendable (AssetID) -> URL?)? = nil
    ) throws {
        let context = try MetalDeviceContext(device: customDevice)
        let cache = try MetalTextureCache(device: context.device)
        let fx = try OpenStarEffectPipeline(deviceContext: context)
        let transitions = try MetalTransitionRenderer(deviceContext: context)
        let optFlow = try OpticalFlowInterpolator(deviceContext: context, textureCache: cache)
        let masks = try MetalMaskPipeline(deviceContext: context)
        let roto = try AIRotoscopeSegmenter(deviceContext: context, textureCache: cache)
        let overlays = OverlayLayerRenderer(deviceContext: context, fontResolver: fontResolver)
        let comp = MetalCompositorEngine(
            context: context,
            effectRenderHook: fx,
            maskRenderHook: masks,
            overlayRenderHook: overlays
        )

        self.deviceContext = context
        self.textureCache = cache
        self.effectPipeline = fx
        self.transitionRenderer = transitions
        self.opticalFlowInterpolator = optFlow
        self.maskPipeline = masks
        self.rotoscopeSegmenter = roto
        self.overlayRenderer = overlays
        self.compositor = comp
        self.audioMixer = MultiTrackAudioMixerEngine()
        self.timelineEngine = TimelineEditEngine()
    }

    /// Reclaims transient GPU & Vision LRU caches (invoke on iOS memory warnings or project close).
    public func purgeMemoryCaches() {
        textureCache.flush()
        opticalFlowInterpolator.clearCache()
        rotoscopeSegmenter.clearCache()
        effectPipeline.temporalHistory.resetAll()
        effectPipeline.lutCache.clear()
    }

    /// Renders a single composition frame at `time` into `targetTexture`, automatically applying
    /// any live FFT `AudioReactiveModifier`s before invoking `MetalCompositorEngine`.
    public func renderCompositionFrame(
        composition: MultiLayerComposition,
        canvas: CanvasSettings,
        at time: MediaTime,
        sources: LayerTextureSource = LayerTextureSource(),
        audioModifiers: [AudioReactiveModifier] = [],
        analysisByTrack: [AudioTrackID: FFTAnalysisTrack] = [:],
        masterFFT: FFTAnalysisTrack? = nil,
        gyroSample: GyroParallaxSample? = nil,
        into targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let effectiveComposition: MultiLayerComposition
        if !audioModifiers.isEmpty && (masterFFT != nil || !analysisByTrack.isEmpty) {
            effectiveComposition = FFTAudioReactiveEngine.modulatedComposition(
                composition,
                modifiers: audioModifiers,
                at: time,
                analysisByTrack: analysisByTrack,
                masterAnalysis: masterFFT
            )
        } else {
            effectiveComposition = composition
        }

        try compositor.render(
            composition: effectiveComposition,
            canvas: canvas,
            at: time,
            sources: sources,
            gyroSample: gyroSample,
            targetTexture: targetTexture,
            commandBuffer: commandBuffer
        )
    }
}
