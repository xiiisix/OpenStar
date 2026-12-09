@preconcurrency import AVFoundation
@preconcurrency import CoreVideo
import Foundation
import Metal
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarMotion

/// Supplies a GPU texture for a `TimelineClip` sampled at a velocity-remapped `sourceTime`.
public typealias TimelineClipFrameProvider = @Sendable (TimelineClip, MediaTime) throws -> (any MTLTexture)?

/// Renders and exports full multi-clip `Timeline` sequences on the Metal GPU, executing
/// `VelocityTimeMapper` time remaps, clip `inlineEffects` via `OpenStarEffectPipeline`,
/// all 9 `TransitionKind` transitions via `MetalTransitionRenderer`, hardware `AVAssetWriter`
/// encoding, and multi-track audio mixdown + FFmpeg 9.0.3 muxing.
public final class TimelineCompositionExporter: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack

    public init(renderStack: OpenStarRenderStack) {
        self.renderStack = renderStack
    }

    /// Renders a single frame of a multi-clip `Timeline` at `playhead` directly into `targetTexture`.
    public func renderTimelineFrame(
        in timeline: Timeline,
        canvas: CanvasSettings,
        at playhead: MediaTime,
        clipFrameProvider: TimelineClipFrameProvider,
        into targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let resolution = renderStack.timelineEngine.resolvePlayback(
            in: timeline,
            at: playhead,
            frameRate: canvas.frameRate
        )

        switch resolution {
        case .empty:
            try clearTexture(targetTexture, color: .black, commandBuffer: commandBuffer)

        case .single(let clip, let clipLocalTime):
            try renderClip(
                clip,
                localTime: clipLocalTime,
                frameRate: canvas.frameRate,
                clipFrameProvider: clipFrameProvider,
                into: targetTexture,
                commandBuffer: commandBuffer
            )

        case .transition(let state, let outgoingLocalTime, let incomingLocalTime):
            let texA = try renderStack.textureCache.makeRenderTarget(
                width: targetTexture.width,
                height: targetTexture.height,
                pixelFormat: targetTexture.pixelFormat
            )
            let texB = try renderStack.textureCache.makeRenderTarget(
                width: targetTexture.width,
                height: targetTexture.height,
                pixelFormat: targetTexture.pixelFormat
            )
            try renderClip(
                state.outgoingClip,
                localTime: outgoingLocalTime,
                frameRate: canvas.frameRate,
                clipFrameProvider: clipFrameProvider,
                into: texA,
                commandBuffer: commandBuffer
            )
            try renderClip(
                state.incomingClip,
                localTime: incomingLocalTime,
                frameRate: canvas.frameRate,
                clipFrameProvider: clipFrameProvider,
                into: texB,
                commandBuffer: commandBuffer
            )
            try renderStack.transitionRenderer.render(
                transition: state.transition,
                outgoing: texA,
                incoming: texB,
                output: targetTexture,
                rawProgress: state.rawProgress,
                commandBuffer: commandBuffer
            )
        }
    }

    /// Exports an entire multi-clip `Timeline` (with velocity curves, inline effects, transitions,
    /// and multi-track audio mixdown) to a hardware-encoded `.mov`/`.mp4` file.
    public func exportTimeline(
        _ timeline: Timeline,
        canvas: CanvasSettings,
        settings: ExportSettings,
        to outputURL: URL,
        clipFrameProvider: TimelineClipFrameProvider,
        audioAssetsByID: [AssetID: StereoAudioBuffer] = [:],
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportOutputReport {
        let totalDuration = timeline.totalDuration
        let durationSec = totalDuration.seconds
        guard durationSec > 0.0 else {
            throw OpenStarStudioError.invalidExportDuration(durationSec)
        }

        let targetSize = OpenStarVideoExporter.resolvedOutputSize(canvas: canvas, settings: settings)
        let width = Swift.max(16, targetSize.width - targetSize.width % 2)
        let height = Swift.max(16, targetSize.height - targetSize.height % 2)
        let fps = settings.frameRate.framesPerSecond
        let frameCount = Swift.max(1, Int((durationSec * fps).rounded()))

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let hasAudioMix = settings.includeAudio && !timeline.audioTracks.isEmpty && !audioAssetsByID.isEmpty
        let videoOnlyURL = hasAudioMix
            ? outputURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)_tl_video.mov")
            : outputURL
        if fileManager.fileExists(atPath: videoOnlyURL.path) {
            try fileManager.removeItem(at: videoOnlyURL)
        }
        if hasAudioMix && fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }

        var didFinishAllSteps = false
        defer {
            if !didFinishAllSteps && hasAudioMix {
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

        let videoSettings = OpenStarVideoExporter.videoOutputSettings(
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
            throw OpenStarStudioError.exportWriterSetupFailed("AVAssetWriter rejected timeline video input.")
        }
        writer.add(videoInput)

        guard writer.startWriting() else {
            throw OpenStarStudioError.exportWriterSetupFailed(writer.error?.localizedDescription ?? "startWriting failed.")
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

            var pbOut: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut)
            guard status == kCVReturnSuccess, let pixelBuffer = pbOut else {
                writer.cancelWriting()
                throw OpenStarStudioError.exportFrameAppendFailed("CVPixelBufferPoolCreatePixelBuffer failed (\(status)).")
            }

            let mediaTime = MediaTime(frameIndex: Int64(frameIndex), frameRate: settings.frameRate)
            let zeroCopy = try renderStack.textureCache.makeTexture(from: pixelBuffer, pixelFormat: .bgra8Unorm)

            guard let commandBuffer = renderStack.deviceContext.commandQueue.makeCommandBuffer() else {
                writer.cancelWriting()
                throw OpenStarMetalError.commandQueueCreationFailed
            }

            try renderTimelineFrame(
                in: timeline,
                canvas: renderCanvas,
                at: mediaTime,
                clipFrameProvider: clipFrameProvider,
                into: zeroCopy.texture,
                commandBuffer: commandBuffer
            )
            commandBuffer.commit()
            commandBuffer.waitUntilCompleted()

            guard adaptor.append(pixelBuffer, withPresentationTime: mediaTime.cmTime) else {
                writer.cancelWriting()
                throw OpenStarStudioError.exportFrameAppendFailed(writer.error?.localizedDescription ?? "append failed at frame \(frameIndex).")
            }

            progress?(Double(frameIndex + 1) / Double(frameCount) * (hasAudioMix ? 0.85 : 1.0))
        }

        videoInput.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw OpenStarStudioError.exportFinishFailed(writer.error?.localizedDescription ?? "status=\(writer.status.rawValue)")
        }

        var didMuxAudio = false
        if hasAudioMix {
            let mixed = try renderStack.audioMixer.renderOfflineMix(
                tracks: timeline.audioTracks,
                assetsByID: audioAssetsByID,
                duration: totalDuration,
                sampleRate: 44_100.0,
                mixerSettings: timeline.audioMixer
            )
            let tempWav = outputURL.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)_tl_audio.wav")
            defer {
                try? fileManager.removeItem(at: videoOnlyURL)
                try? fileManager.removeItem(at: tempWav)
            }
            try MultiTrackAudioMixerEngine.writeWAV(mixed, to: tempWav)
            let muxArgs = FFmpegCommandBuilder()
                .input(videoOnlyURL)
                .input(tempWav)
                .videoCodec(.copy)
                .audioCodec(.aac)
                .extra(["-b:a", "192k", "-shortest", "-movflags", "+faststart"])
                .output(outputURL)
            try await FFmpegEngine.runChecked(muxArgs)
            didMuxAudio = true
            progress?(1.0)
        }

        didFinishAllSteps = true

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
            hasAudioTrack: didMuxAudio
        )
    }

    // MARK: - Private Clip Rendering

    private func renderClip(
        _ clip: TimelineClip,
        localTime: MediaTime,
        frameRate: FrameRate,
        clipFrameProvider: TimelineClipFrameProvider,
        into targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let mapper = VelocityTimeMapper(clip: clip, sourceFrameRate: frameRate)
        let sample = mapper.sample(atTimelineTime: localTime)

        guard let sourceTexture = try clipFrameProvider(clip, sample.sourceTime) else {
            try clearTexture(targetTexture, color: .black, commandBuffer: commandBuffer)
            return
        }

        let enabledFX = clip.inlineEffects.filter(\.isEnabled)
        if enabledFX.isEmpty {
            try copyOrScale(sourceTexture, into: targetTexture, commandBuffer: commandBuffer)
            return
        }

        let width = targetTexture.width
        let height = targetTexture.height
        let scratchA = try renderStack.textureCache.makeRenderTarget(width: width, height: height, pixelFormat: targetTexture.pixelFormat)
        let scratchB = try renderStack.textureCache.makeRenderTarget(width: width, height: height, pixelFormat: targetTexture.pixelFormat)

        try copyOrScale(sourceTexture, into: scratchA, commandBuffer: commandBuffer)

        var currentInput: any MTLTexture = scratchA
        var currentOutput: any MTLTexture = scratchB

        for (index, fx) in enabledFX.enumerated() {
            let isLast = (index == enabledFX.count - 1)
            let dest = isLast ? targetTexture : currentOutput
            try renderStack.effectPipeline.apply(
                effect: fx,
                input: currentInput,
                output: dest,
                time: localTime,
                commandBuffer: commandBuffer,
                auxiliaryTextures: [:]
            )
            if !isLast {
                let nextIn = currentOutput
                currentOutput = currentInput
                currentInput = nextIn
            }
        }
    }

    private func clearTexture(
        _ texture: any MTLTexture,
        color: ColorRGBA,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: color.r, green: color.g, blue: color.b, alpha: color.a)
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        enc.endEncoding()
    }

    private func copyOrScale(
        _ source: any MTLTexture,
        into destination: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        if source.width == destination.width &&
           source.height == destination.height &&
           source.pixelFormat == destination.pixelFormat {
            guard let blit = commandBuffer.makeBlitCommandEncoder() else {
                throw OpenStarMetalError.renderEncoderCreationFailed
            }
            blit.copy(
                from: source,
                sourceSlice: 0,
                sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: source.width, height: source.height, depth: 1),
                to: destination,
                destinationSlice: 0,
                destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
            )
            blit.endEncoding()
            return
        }

        // Aspect-fit GPU scale using MetalCompositorEngine's full-frame pipeline
        let tempLayer = Layer(name: "ClipFrame", zIndex: 0, kind: .photo(assetID: AssetID()))
        let comp = MultiLayerComposition(name: "Scale", duration: MediaTime(seconds: 1.0), layers: [tempLayer])
        let canvas = CanvasSettings(
            aspectRatio: .custom(width: destination.width, height: destination.height),
            resolution: PixelSize(width: destination.width, height: destination.height)
        )
        let sources = LayerTextureSource(texturesByLayerID: [tempLayer.id: source])
        try renderStack.compositor.render(
            composition: comp,
            canvas: canvas,
            at: .zero,
            sources: sources,
            targetTexture: destination,
            commandBuffer: commandBuffer
        )
    }
}
