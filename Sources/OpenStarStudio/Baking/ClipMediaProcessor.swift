@preconcurrency import AVFoundation
@preconcurrency import CoreVideo
import Foundation
import Metal
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarMotion

/// Result of separating/extracting a video clip's audio track via FFmpeg 9.0.3.
public struct ExtractedClipAudioResult: Sendable, Equatable {
    public var audioAsset: MediaAsset
    public var audioClip: AudioClip
    public var trackID: AudioTrackID
    public var wavURL: URL
    public var waveform: WaveformSummary

    public init(
        audioAsset: MediaAsset,
        audioClip: AudioClip,
        trackID: AudioTrackID,
        wavURL: URL,
        waveform: WaveformSummary
    ) {
        self.audioAsset = audioAsset
        self.audioClip = audioClip
        self.trackID = trackID
        self.wavURL = wavURL
        self.waveform = waveform
    }
}

/// Result of reversing a video clip into a smooth zero-lag reversed proxy via FFmpeg 9.0.3.
public struct ReversedClipMediaResult: Sendable, Equatable {
    public var reversedAsset: MediaAsset
    public var fileURL: URL
    public var updatedClip: TimelineClip

    public init(reversedAsset: MediaAsset, fileURL: URL, updatedClip: TimelineClip) {
        self.reversedAsset = reversedAsset
        self.fileURL = fileURL
        self.updatedClip = updatedClip
    }
}

/// High-level FFmpeg 9.0.3 & GPU Optical-Flow clip processor powering:
/// - **Extract Audio from Video Clip** (detach audio to editable `.extractedVideoAudio` track + waveform)
/// - **Reverse Video + Audio Proxy** (instant zero-stall scrubbing for reversed clips)
/// - **Retimed Slow-Mo Bake** (`VelocityTimeMapper` + GPU frame interpolation -> smooth `.mov` proxy)
public final class ClipMediaProcessor: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack
    public let frameCache: VideoFrameSourceCache

    public init(renderStack: OpenStarRenderStack, frameCache: VideoFrameSourceCache) {
        self.renderStack = renderStack
        self.frameCache = frameCache
    }

    /// Extracts audio from a timeline clip via bundled **FFmpeg 9.0.3** into a 16-bit PCM WAV,
    /// computes its `vDSP` `WaveformSummary`, attaches it on an `.extractedVideoAudio` track,
    /// and mutes the original video clip to prevent double audio.
    public func extractAudioFromClip(
        clipID: ClipID,
        in project: inout OpenStarProject,
        projectDirectory: URL,
        sampleRate: Int = 44_100
    ) async throws -> ExtractedClipAudioResult {
        guard let clipIdx = project.timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        let clip = project.timeline.clips[clipIdx]
        let sourceAssetID = clip.bakedAssetID ?? clip.sourceAssetID
        guard let asset = project.assets[sourceAssetID] else {
            throw OpenStarStudioError.unsupportedMediaImport("Source asset not registered for clip '\(clip.name)'.")
        }

        let sourceURL = projectDirectory.appendingPathComponent(asset.relativePath)
        let probe = try await FFmpegEngine.probe(sourceURL)
        guard !probe.audioStreams.isEmpty else {
            throw OpenStarStudioError.unsupportedMediaImport("Clip '\(clip.name)' has no audio stream to extract.")
        }

        let fm = FileManager.default
        let mediaDir = projectDirectory.appendingPathComponent("Media", isDirectory: true)
        try fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let wavName = "extracted_\(UUID().uuidString.prefix(8)).wav"
        let relPath = "Media/\(wavName)"
        let wavURL = projectDirectory.appendingPathComponent(relPath)

        let args = FFmpegPresets.extractAudioWAV(input: sourceURL, output: wavURL, sampleRate: sampleRate)
        try await FFmpegEngine.runChecked(args)

        let (monoSamples, resolvedRate) = try AudioWaveformAnalyzer.loadMonoPCM(from: wavURL)
        let waveform = try AudioWaveformAnalyzer.analyzeWaveform(samples: monoSamples, sampleRate: resolvedRate, binCount: 160)
        let duration = MediaTime(seconds: waveform.durationSeconds)

        let audioAsset = MediaAsset(
            kind: .audio,
            relativePath: relPath,
            originalFilename: wavName,
            duration: duration
        )
        project.registerAsset(audioAsset)

        let audioClip = AudioClip(
            name: "\(clip.name) Audio",
            assetID: audioAsset.id,
            timelineStart: clip.timelineStart,
            sourceRange: MediaTimeRange(start: .zero, duration: duration),
            extractedFromClipID: clip.id
        )

        let trackID: AudioTrackID
        if let existingIdx = project.timeline.audioTracks.firstIndex(where: { $0.role == .extractedVideoAudio }) {
            project.timeline.audioTracks[existingIdx].clips.append(audioClip)
            trackID = project.timeline.audioTracks[existingIdx].id
        } else {
            let newTrack = AudioTrack(name: "Extracted Audio", role: .extractedVideoAudio, clips: [audioClip])
            project.timeline.audioTracks.append(newTrack)
            trackID = newTrack.id
        }

        // Mute original video clip so audio is controlled strictly on the detached audio track
        project.timeline.clips[clipIdx].isMuted = true

        return ExtractedClipAudioResult(
            audioAsset: audioAsset,
            audioClip: audioClip,
            trackID: trackID,
            wavURL: wavURL,
            waveform: waveform
        )
    }

    /// Reverses a video clip (and its audio if present) into a standalone forward-decodable proxy
    /// using bundled **FFmpeg 9.0.3**, updating the clip's `bakedAssetID` for zero-stall playback.
    public func reverseClipMedia(
        clipID: ClipID,
        in project: inout OpenStarProject,
        projectDirectory: URL,
        codec: FFmpegVideoCodec = .mpeg4
    ) async throws -> ReversedClipMediaResult {
        guard let clipIdx = project.timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        let clip = project.timeline.clips[clipIdx]
        let sourceAssetID = clip.bakedAssetID ?? clip.sourceAssetID
        guard let asset = project.assets[sourceAssetID] else {
            throw OpenStarStudioError.unsupportedMediaImport("Source asset not registered for clip '\(clip.name)'.")
        }

        let sourceURL = projectDirectory.appendingPathComponent(asset.relativePath)
        let probe = try await FFmpegEngine.probe(sourceURL)
        let hasAudio = !probe.audioStreams.isEmpty

        let fm = FileManager.default
        let bakedDir = projectDirectory.appendingPathComponent("Baked", isDirectory: true)
        try fm.createDirectory(at: bakedDir, withIntermediateDirectories: true)

        let outName = "reversed_\(UUID().uuidString.prefix(8)).mp4"
        let relPath = "Baked/\(outName)"
        let outURL = projectDirectory.appendingPathComponent(relPath)

        let args: [String]
        if hasAudio {
            args = FFmpegPresets.reverse(input: sourceURL, output: outURL, codec: codec)
        } else {
            args = FFmpegCommandBuilder()
                .input(sourceURL)
                .videoFilters(["reverse"])
                .videoCodec(codec)
                .pixelFormat("yuv420p")
                .noAudio()
                .output(outURL)
        }
        try await FFmpegEngine.runChecked(args)

        let outProbe = try await FFmpegEngine.probe(outURL)
        let videoStream = outProbe.videoStreams.first
        let pixelSize = PixelSize(
            width: Swift.max(2, videoStream?.width ?? asset.pixelSize?.width ?? project.canvas.resolution.width),
            height: Swift.max(2, videoStream?.height ?? asset.pixelSize?.height ?? project.canvas.resolution.height)
        )
        let reversedAsset = MediaAsset(
            kind: .bakedClip,
            relativePath: relPath,
            originalFilename: outName,
            pixelSize: pixelSize,
            duration: outProbe.durationSeconds.map { MediaTime(seconds: $0) } ?? asset.duration,
            frameRate: asset.frameRate ?? project.canvas.frameRate
        )
        project.registerAsset(reversedAsset)

        project.timeline.clips[clipIdx].bakedAssetID = reversedAsset.id
        project.timeline.clips[clipIdx].directionMode = .reverse
        project.timeline.clips[clipIdx].bakeState = .fresh

        return ReversedClipMediaResult(
            reversedAsset: reversedAsset,
            fileURL: outURL,
            updatedClip: project.timeline.clips[clipIdx]
        )
    }

    /// Bakes a velocity-ramped `TimelineClip` frame-by-frame using `VelocityTimeMapper` and
    /// `OpticalFlowInterpolator` (`.frameBlend` / `.nearest`) into a smooth `.mov` proxy.
    public func bakeRetimedVelocityClip(
        clipID: ClipID,
        in project: inout OpenStarProject,
        projectDirectory: URL,
        outputSettings: ExportSettings = ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 14.0, includeAudio: false)
    ) async throws -> ExportOutputReport {
        guard let clipIdx = project.timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        let clip = project.timeline.clips[clipIdx]
        let mapper = VelocityTimeMapper(clip: clip, sourceFrameRate: outputSettings.frameRate)
        let durationSec = mapper.resolvedTimelineDuration.seconds
        guard durationSec > 0.0 else {
            throw OpenStarStudioError.invalidExportDuration(durationSec)
        }

        let targetSize = OpenStarVideoExporter.resolvedOutputSize(canvas: project.canvas, settings: outputSettings)
        let width = Swift.max(16, targetSize.width - targetSize.width % 2)
        let height = Swift.max(16, targetSize.height - targetSize.height % 2)
        let frameCount = Swift.max(1, Int((durationSec * outputSettings.frameRate.framesPerSecond).rounded()))

        let bakedDir = projectDirectory.appendingPathComponent("Baked", isDirectory: true)
        try FileManager.default.createDirectory(at: bakedDir, withIntermediateDirectories: true)
        let outName = "velocity_\(UUID().uuidString.prefix(8)).mov"
        let relPath = "Baked/\(outName)"
        let outURL = projectDirectory.appendingPathComponent(relPath)

        let writer = try AVAssetWriter(outputURL: outURL, fileType: .mov)
        let videoSettings = OpenStarVideoExporter.videoOutputSettings(pixelSize: PixelSize(width: width, height: height), settings: outputSettings)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        guard writer.canAdd(input) else {
            throw OpenStarStudioError.exportWriterSetupFailed("AVAssetWriter rejected retimed velocity input.")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw OpenStarStudioError.exportWriterSetupFailed(writer.error?.localizedDescription ?? "startWriting failed.")
        }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else {
            writer.cancelWriting()
            throw OpenStarStudioError.exportPixelBufferPoolUnavailable
        }

        let snapshotProject = project
        let assetID = clip.sourceAssetID
        let computeScratch = try renderStack.textureCache.makeRenderTarget(
            width: width,
            height: height,
            pixelFormat: .bgra8Unorm,
            usage: [.renderTarget, .shaderRead, .shaderWrite]
        )

        for frameIndex in 0..<frameCount {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
                try Task.checkCancellation()
            }

            var pbOut: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut)
            guard status == kCVReturnSuccess, let pb = pbOut else {
                writer.cancelWriting()
                throw OpenStarStudioError.exportFrameAppendFailed("PixelBufferPool allocation failed (\(status)).")
            }

            let mediaTime = MediaTime(frameIndex: Int64(frameIndex), frameRate: outputSettings.frameRate)
            let sample = mapper.sample(atTimelineTime: mediaTime)
            let zeroCopy = try renderStack.textureCache.makeTexture(from: pb, pixelFormat: .bgra8Unorm)

            guard let cmd = renderStack.deviceContext.commandQueue.makeCommandBuffer() else {
                writer.cancelWriting()
                throw OpenStarMetalError.commandQueueCreationFailed
            }

            let texA = try frameCache.texture(for: assetID, in: snapshotProject, projectDirectory: projectDirectory, at: sample.previousFrameTime, frameRate: outputSettings.frameRate)
            let texB = try frameCache.texture(for: assetID, in: snapshotProject, projectDirectory: projectDirectory, at: sample.nextFrameTime, frameRate: outputSettings.frameRate)

            if let a = texA, let b = texB {
                let sameSize = (a.width == width && a.height == height)
                let interpMode: FrameInterpolationMode = (sameSize && (sample.recommendedMode == .nearest || sample.isFrozen)) ? .nearest : .frameBlend
                try renderStack.opticalFlowInterpolator.interpolateTextures(
                    frameA: a,
                    frameB: b,
                    flowForward: nil,
                    flowBackward: nil,
                    alpha: sample.blendFraction,
                    mode: interpMode,
                    output: computeScratch,
                    commandBuffer: cmd
                )
                guard let blit = cmd.makeBlitCommandEncoder() else {
                    writer.cancelWriting()
                    throw OpenStarMetalError.renderEncoderCreationFailed
                }
                blit.copy(
                    from: computeScratch,
                    sourceSlice: 0,
                    sourceLevel: 0,
                    sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                    sourceSize: MTLSize(width: width, height: height, depth: 1),
                    to: zeroCopy.texture,
                    destinationSlice: 0,
                    destinationLevel: 0,
                    destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                )
                blit.endEncoding()
            } else {
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = zeroCopy.texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
                cmd.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
            }

            cmd.commit()
            cmd.waitUntilCompleted()

            guard adaptor.append(pb, withPresentationTime: mediaTime.cmTime) else {
                writer.cancelWriting()
                throw OpenStarStudioError.exportFrameAppendFailed(writer.error?.localizedDescription ?? "append failed.")
            }
        }

        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw OpenStarStudioError.exportFinishFailed(writer.error?.localizedDescription ?? "finishWriting failed.")
        }

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: outURL.path)
        let bytes = (fileAttrs[.size] as? NSNumber)?.int64Value ?? 0

        let bakedAsset = MediaAsset(
            kind: .bakedClip,
            relativePath: relPath,
            originalFilename: outName,
            pixelSize: PixelSize(width: width, height: height),
            duration: mapper.resolvedTimelineDuration,
            frameRate: outputSettings.frameRate
        )
        project.registerAsset(bakedAsset)
        project.timeline.clips[clipIdx].bakedAssetID = bakedAsset.id
        project.timeline.clips[clipIdx].bakeState = .fresh

        return ExportOutputReport(
            outputURL: outURL,
            pixelSize: PixelSize(width: width, height: height),
            frameRate: outputSettings.frameRate,
            codec: outputSettings.codec,
            frameCount: frameCount,
            durationSeconds: durationSec,
            fileSizeBytes: bytes,
            hasAudioTrack: false
        )
    }
}
