import Foundation
import Metal
import OpenStarCore
import OpenStarMetal

public enum OpenStarAudioError: Error, Sendable, LocalizedError, Equatable {
    case unreadableAudioFile(String)
    case emptyAudioSignal
    case invalidSampleRate(Double)
    case invalidFFTSize(Int)
    case audioEngineConfigurationFailed(String)
    case wavWriteFailed(String)
    case graphicsContextCreationFailed(width: Int, height: Int)
    case stagingTextureCreationFailed(width: Int, height: Int)
    case blitEncoderCreationFailed
    case customFontLoadFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableAudioFile(let path):
            return "Unable to read audio file at '\(path)'."
        case .emptyAudioSignal:
            return "Audio buffer contains zero frames."
        case .invalidSampleRate(let rate):
            return "Invalid audio sample rate: \(rate)."
        case .invalidFFTSize(let size):
            return "FFT window size must be a power of two >= 64 (got \(size))."
        case .audioEngineConfigurationFailed(let reason):
            return "Audio mixer configuration failed: \(reason)"
        case .wavWriteFailed(let reason):
            return "Failed to write WAV output: \(reason)"
        case .graphicsContextCreationFailed(let w, let h):
            return "Failed to create CoreGraphics bitmap context (\(w)x\(h))."
        case .stagingTextureCreationFailed(let w, let h):
            return "Failed to create Metal staging texture (\(w)x\(h))."
        case .blitEncoderCreationFailed:
            return "Failed to create MTLBlitCommandEncoder for overlay upload."
        case .customFontLoadFailed(let path):
            return "Failed to register custom font at '\(path)'."
        }
    }
}

/// Unified `OverlayLayerRenderHook` connecting `Typography3DRenderer` and `NeonPaintRenderer`
/// directly into `MetalCompositorEngine` for `.text3D` and `.neonPaint` layers.
public final class OverlayLayerRenderer: OverlayLayerRenderHook, @unchecked Sendable {
    public let typographyRenderer: Typography3DRenderer
    public let paintRenderer: NeonPaintRenderer

    public init(
        deviceContext: MetalDeviceContext,
        evaluator: PropertyEvaluator = PropertyEvaluator(),
        fontResolver: (@Sendable (AssetID) -> URL?)? = nil
    ) {
        self.typographyRenderer = Typography3DRenderer(
            device: deviceContext.device,
            evaluator: evaluator,
            fontResolver: fontResolver
        )
        self.paintRenderer = NeonPaintRenderer(device: deviceContext.device)
    }

    public func renderTypography(
        spec: TypographySpec,
        time: MediaTime,
        frameRate: FrameRate,
        targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        try typographyRenderer.render(
            spec: spec,
            time: time,
            frameRate: frameRate,
            into: targetTexture,
            commandBuffer: commandBuffer
        )
    }

    public func renderNeonPaint(
        spec: NeonPaintSpec,
        time: MediaTime,
        frameRate: FrameRate,
        targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        try paintRenderer.render(
            spec: spec,
            time: time,
            frameRate: frameRate,
            into: targetTexture,
            commandBuffer: commandBuffer
        )
    }
}

/// Retains CPU-uploaded staging `MTLTexture` instances until the GPU command buffer finishes.
internal struct OverlayStagingTextureBox: @unchecked Sendable {
    let texture: any MTLTexture
}
