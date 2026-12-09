@preconcurrency import AVFoundation
@preconcurrency import CoreVideo
import Foundation
import Metal
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal

/// Summary returned after a completed hardware video or animated GIF export.
public struct ExportOutputReport: Sendable, Equatable {
    public var outputURL: URL
    public var pixelSize: PixelSize
    public var frameRate: FrameRate
    public var codec: ExportCodec
    public var frameCount: Int
    public var durationSeconds: Double
    public var fileSizeBytes: Int64
    public var hasAudioTrack: Bool

    public init(
        outputURL: URL,
        pixelSize: PixelSize,
        frameRate: FrameRate,
        codec: ExportCodec,
        frameCount: Int,
        durationSeconds: Double,
        fileSizeBytes: Int64,
        hasAudioTrack: Bool
    ) {
        self.outputURL = outputURL
        self.pixelSize = pixelSize
        self.frameRate = frameRate
        self.codec = codec
        self.frameCount = frameCount
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
        self.hasAudioTrack = hasAudioTrack
    }
}

/// Hardware `AVAssetWriter` + Metal GPU + `OpenStarFFmpeg` exporter supporting H.264, HEVC,
/// ProRes 422, ProRes 4444 (with alpha), audio mixdown muxing, and FFmpeg animated GIF export.
public final class OpenStarVideoExporter: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack

    public init(renderStack: OpenStarRenderStack) {
        self.renderStack = renderStack
    }

    /// Resolves concrete even-aligned output dimensions from `ExportSettings` and `CanvasSettings`.
    public static func resolvedOutputSize(
        canvas: CanvasSettings,
        settings: ExportSettings
    ) -> PixelSize {
        if let shortEdge = settings.resolutionPreset.shortEdgePixels {
            return canvas.aspectRatio.resolvedPixelSize(shortEdge: shortEdge)
        }
        return canvas.resolution
    }

    /// Builds `AVAssetWriterInput` output settings dictionary for any `ExportCodec`.
    public static func videoOutputSettings(
        pixelSize: PixelSize,
        settings: ExportSettings
    ) -> [String: Any] {
        let width = Swift.max(16, pixelSize.width - pixelSize.width % 2)
        let height = Swift.max(16, pixelSize.height - pixelSize.height % 2)
        let codecType: AVVideoCodecType
        switch settings.codec {
        case .h264:
            codecType = .h264
        case .hevc:
            codecType = .hevc
        case .proRes422:
            codecType = .proRes422
        case .proRes4444Alpha:
            codecType = .proRes4444
        }

        var output: [String: Any] = [
            AVVideoCodecKey: codecType,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]

        if settings.codec == .h264 || settings.codec == .hevc {
            let bitsPerSecond = Int((settings.bitrateMbps * 1_000_000.0).rounded())
            output[AVVideoCompressionPropertiesKey] = [
                AVVideoAverageBitRateKey: bitsPerSecond,
                AVVideoExpectedSourceFrameRateKey: Int(settings.frameRate.framesPerSecond.rounded())
            ]
        }
        return output
    }

    /// Renders a `MultiLayerComposition` frame-by-frame on the Metal GPU into a hardware-encoded
    /// `.mov`/`.mp4` video file, optionally muxing a mixed `StereoAudioBuffer` track via FFmpeg.
    public func exportComposition(
        _ composition: MultiLayerComposition,
        canvas: CanvasSettings,
        settings: ExportSettings,
        to outputURL: URL,
        audioMix: StereoAudioBuffer? = nil,
        audioModifiers: [AudioReactiveModifier] = [],
        masterFFT: FFTAnalysisTrack? = nil,
        frameSourceProvider: (@Sendable (MediaTime) throws -> LayerTextureSource)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportOutputReport {
        let durationSec = composition.duration.seconds
        guard durationSec > 0.0 else {
            throw OpenStarStudioError.invalidExportDuration(durationSec)
        }

        let targetSize = Self.resolvedOutputSize(canvas: canvas, settings: settings)
        let width = Swift.max(16, targetSize.width - targetSize.width % 2)
        let height = Swift.max(16, targetSize.height - targetSize.height % 2)
        let fps = settings.frameRate.framesPerSecond
        let frameCount = Swift.max(1, Int((durationSec * fps).rounded()))

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let needsAudioMux = settings.includeAudio && audioMix != nil && (audioMix?.frameCount ?? 0) > 0
        let videoOnlyURL = needsAudioMux
            ? outputURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)_video.mov")
            : outputURL
        if fileManager.fileExists(atPath: videoOnlyURL.path) {
            try fileManager.removeItem(at: videoOnlyURL)
        }
        if needsAudioMux && fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }

        var didCompleteExport = false
        defer {
            if !didCompleteExport && needsAudioMux {
                try? fileManager.removeItem(at: videoOnlyURL)
            }
        }

        let fileType: AVFileType = outputURL.pathExtension.lowercased() == "mp4" && !settings.codec.supportsAlphaChannel
            ? .mp4
            : .mov

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: videoOnlyURL, fileType: fileType)
        } catch {
            throw OpenStarStudioError.exportWriterSetupFailed(error.localizedDescription)
        }

        let videoSettings = Self.videoOutputSettings(
            pixelSize: PixelSize(width: width, height: height),
            settings: settings
        )
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )

        guard writer.canAdd(videoInput) else {
            throw OpenStarStudioError.exportWriterSetupFailed("AVAssetWriter rejected video input for codec \(settings.codec.rawValue).")
        }
        writer.add(videoInput)

        guard writer.startWriting() else {
            throw OpenStarStudioError.exportWriterSetupFailed(writer.error?.localizedDescription ?? "Unknown startWriting error.")
        }
        writer.startSession(atSourceTime: .zero)

        guard let pool = adaptor.pixelBufferPool else {
            writer.cancelWriting()
            throw OpenStarStudioError.exportPixelBufferPoolUnavailable
        }

        var renderCanvas = canvas
        renderCanvas.resolution = PixelSize(width: width, height: height)
        renderCanvas.frameRate = settings.frameRate

        for frameIndex in 0..<frameCount {
            try Task.checkCancellation()

            while !videoInput.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
                try Task.checkCancellation()
            }

            var pixelBufferOut: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
            guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
                writer.cancelWriting()
                throw OpenStarStudioError.exportFrameAppendFailed("CVPixelBufferPoolCreatePixelBuffer failed (\(status)).")
            }

            let mediaTime = MediaTime(frameIndex: Int64(frameIndex), frameRate: settings.frameRate)
            let zeroCopy = try renderStack.textureCache.makeTexture(from: pixelBuffer, pixelFormat: .bgra8Unorm)
            let sources = try frameSourceProvider?(mediaTime) ?? LayerTextureSource()

            guard let commandBuffer = renderStack.deviceContext.commandQueue.makeCommandBuffer() else {
                writer.cancelWriting()
                throw OpenStarMetalError.commandQueueCreationFailed
            }

            try renderStack.renderCompositionFrame(
                composition: composition,
                canvas: renderCanvas,
                at: mediaTime,
                sources: sources,
                audioModifiers: audioModifiers,
                masterFFT: masterFFT,
                into: zeroCopy.texture,
                commandBuffer: commandBuffer
            )
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()

            let pts = mediaTime.cmTime
            guard adaptor.append(pixelBuffer, withPresentationTime: pts) else {
                writer.cancelWriting()
                throw OpenStarStudioError.exportFrameAppendFailed(writer.error?.localizedDescription ?? "append returned false at frame \(frameIndex).")
            }

            progress?(Double(frameIndex + 1) / Double(frameCount) * (needsAudioMux ? 0.85 : 1.0))
        }

        videoInput.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw OpenStarStudioError.exportFinishFailed(writer.error?.localizedDescription ?? "status=\(writer.status.rawValue)")
        }

        // Mux mixed stereo audio WAV alongside the rendered video using FFmpeg 9.0.3
        if needsAudioMux, let mix = audioMix {
            let tempWav = outputURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)_audio.wav")
            defer {
                try? fileManager.removeItem(at: videoOnlyURL)
                try? fileManager.removeItem(at: tempWav)
            }
            try MultiTrackAudioMixerEngine.writeWAV(mix, to: tempWav)
            let muxArgs = FFmpegCommandBuilder()
                .input(videoOnlyURL)
                .input(tempWav)
                .videoCodec(.copy)
                .audioCodec(.aac)
                .extra(["-b:a", "192k", "-shortest", "-movflags", "+faststart"])
                .output(outputURL)
            try await FFmpegEngine.runChecked(muxArgs)
            progress?(1.0)
        }

        didCompleteExport = true

        let attrs = try fileManager.attributesOfItem(atPath: outputURL.path)
        let sizeBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        return ExportOutputReport(
            outputURL: outputURL,
            pixelSize: PixelSize(width: width, height: height),
            frameRate: settings.frameRate,
            codec: settings.codec,
            frameCount: frameCount,
            durationSeconds: durationSec,
            fileSizeBytes: sizeBytes,
            hasAudioTrack: needsAudioMux
        )
    }

    /// Exports a `MultiLayerComposition` as a high-quality palette-optimized animated GIF
    /// via Metal GPU rendering followed by `FFmpegPresets.animatedGIF`.
    public func exportAnimatedGIF(
        _ composition: MultiLayerComposition,
        canvas: CanvasSettings,
        to gifURL: URL,
        width: Int = 360,
        fps: Double = 15.0,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let tempVideo = gifURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)_gifsrc.mov")
        defer { try? FileManager.default.removeItem(at: tempVideo) }

        let tempSettings = ExportSettings(
            resolutionPreset: .custom,
            frameRate: .fps30,
            codec: .h264,
            bitrateMbps: 12.0,
            includeAudio: false
        )
        _ = try await exportComposition(
            composition,
            canvas: canvas,
            settings: tempSettings,
            to: tempVideo,
            progress: { p in progress?(p * 0.7) }
        )

        let args = FFmpegPresets.animatedGIF(input: tempVideo, output: gifURL, width: width, fps: fps)
        try await FFmpegEngine.runChecked(args)
        progress?(1.0)
        return gifURL
    }
}
