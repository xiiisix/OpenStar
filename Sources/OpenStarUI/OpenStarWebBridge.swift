@preconcurrency import CoreGraphics
@preconcurrency import CoreVideo
import Foundation
import ImageIO
import Metal
import UIKit
@preconcurrency import Vision
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarMotion
import OpenStarQR
import OpenStarShaders
import OpenStarStudio
import OpenStarVision

public enum OpenStarUIError: Error, Sendable, LocalizedError {
    case unknownCommand(String)
    case invalidPayload(String)
    case metalRenderUnavailable(String)
    case personSegmentationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unknownCommand(let cmd):
            return "Unknown OpenStar bridge command '\(cmd)'."
        case .invalidPayload(let reason):
            return "Invalid bridge payload: \(reason)"
        case .metalRenderUnavailable(let reason):
            return "Metal GPU render unavailable: \(reason)"
        case .personSegmentationFailed(let reason):
            return "Person segmentation failed: \(reason)"
        }
    }
}

/// Thread-safe native engine bridge connecting the Video Star UI (`WKWebView`) directly to
/// OpenStar's Metal GPU (`OpenStarEffectPipeline` / 50 atomic shaders / 2,738 `MegaEffectLibrary` FX),
/// Vision AI Rotoscoping, `OSQR1` QR Codec/Cards, 60+ `MultiLayerTemplateLibrary` presets,
/// bundled **FFmpeg 9.0.3**, and iOS Photo Library saving.
public final class OpenStarWebBridge: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack
    public let frameCache: VideoFrameSourceCache
    public let thumbnailGenerator: ThumbnailStripGenerator
    public let exporter: OpenStarVideoExporter

    public init(renderStack: OpenStarRenderStack? = nil) throws {
        let resolved = try renderStack ?? OpenStarRenderStack()
        self.renderStack = resolved
        self.frameCache = VideoFrameSourceCache(deviceContext: resolved.deviceContext)
        self.thumbnailGenerator = ThumbnailStripGenerator(renderStack: resolved)
        self.exporter = OpenStarVideoExporter(renderStack: resolved)
    }

    /// Reclaims all GPU, Vision, thumbnail, and video frame caches (call on iOS memory warnings).
    public func purgeMemoryCaches() {
        renderStack.purgeMemoryCaches()
        frameCache.purgeCache()
        thumbnailGenerator.purgeCache()
    }

    /// Executes a `VNGeneratePersonSegmentationRequest` on JPEG/PNG image bytes, returning
    /// `{ width, height, bytes (base64 1-byte-per-pixel alpha) }` matching `masking.js`'s `personMask` contract.
    public func segmentPersonMask(fromBase64 encodedImage: String) throws -> [String: Any] {
        guard encodedImage.count <= 6_000_000,
              let imageData = Data(base64Encoded: encodedImage) else {
            throw OpenStarUIError.personSegmentationFailed("Choose an image layer.")
        }

        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        do {
            try VNImageRequestHandler(data: imageData, options: [:]).perform([request])
        } catch {
            throw OpenStarUIError.personSegmentationFailed(error.localizedDescription)
        }

        guard let buffer = request.results?.first?.pixelBuffer,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            throw OpenStarUIError.personSegmentationFailed("A person could not be isolated in this frame.")
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let address = CVPixelBufferGetBaseAddress(buffer) else {
            throw OpenStarUIError.personSegmentationFailed("Missing mask pixel buffer address.")
        }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var alpha = Data(capacity: width * height)
        for row in 0..<height {
            let rowPtr = address.advanced(by: row * stride).assumingMemoryBound(to: UInt8.self)
            alpha.append(rowPtr, count: width)
        }

        guard alpha.contains(where: { $0 > 127 }) else {
            throw OpenStarUIError.personSegmentationFailed("A person could not be isolated in this frame.")
        }

        return [
            "width": width,
            "height": height,
            "bytes": alpha.base64EncodedString()
        ]
    }

    /// Converts `.webm` or non-Apple video bytes into a universal iOS Photos-compatible `.mp4`
    /// using bundled **FFmpeg 9.0.3 (LGPL-3.0)**. Returns `(data, suggestedFileName)`.
    public func ensureIOSCompatibleVideo(_ rawBytes: Data, named fileName: String) async throws -> (data: Data, fileName: String) {
        let lower = fileName.lowercased()
        guard lower.hasSuffix(".webm") || lower.hasSuffix(".mkv") || lower.hasSuffix(".avi") else {
            return (rawBytes, fileName)
        }
        guard FFmpegEngine.isLinked else {
            return (rawBytes, fileName)
        }

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("OpenStarTranscode_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let safeBase = ((fileName as NSString).deletingPathExtension as NSString).lastPathComponent
        let cleanBase = safeBase.isEmpty ? "OpenStarClip" : safeBase
        let inputURL = tempDir.appendingPathComponent((fileName as NSString).lastPathComponent)
        let outputName = "\(cleanBase).mp4"
        let outputURL = tempDir.appendingPathComponent(outputName)
        try rawBytes.write(to: inputURL, options: .atomic)

        let probe = try? await FFmpegEngine.probe(inputURL)
        let hasAudio = !(probe?.audioStreams.isEmpty ?? true)
        var builder = FFmpegCommandBuilder()
            .input(inputURL)
            .videoCodec(.mpeg4)
            .videoBitrate(megabitsPerSecond: 14.0)
            .pixelFormat("yuv420p")
        if hasAudio {
            builder = builder.audioCodec(.aac).extra(["-b:a", "192k"])
        } else {
            builder = builder.noAudio()
        }
        let args = builder.extra(["-movflags", "+faststart"]).output(outputURL)
        try await FFmpegEngine.runChecked(args)

        let mp4Bytes = try Data(contentsOf: outputURL)
        return (mp4Bytes, outputName)
    }

    /// Dispatches structured JSON commands sent from `openstar-bridge.js` via `openstarNative`.
    public func handleCommand(_ action: String, payload: [String: Any]) async throws -> [String: Any] {
        switch action {
        case "engineInfo":
            return [
                "deviceName": renderStack.deviceContext.device.name,
                "atomicShaderCount": renderStack.effectPipeline.supportedEffects.count,
                "megaEffectCount": MegaEffectLibrary.totalCount,
                "templateCount": MultiLayerTemplateLibrary.totalCount,
                "blendModeCount": BlendMode.allCases.count,
                "ffmpegLinked": FFmpegEngine.isLinked,
                "ffmpegVersion": FFmpegEngine.ffmpegVersion,
                "schemaVersion": OpenStarSchemaVersion.current.semanticString
            ]

        case "searchEffects":
            let query = (payload["query"] as? String) ?? ""
            let limit = Swift.min(Swift.max((payload["limit"] as? Int) ?? 60, 1), 200)
            let category: MegaEffectCategory?
            if let rawCat = payload["category"] as? String, !rawCat.isEmpty {
                category = MegaEffectCategory(rawValue: rawCat)
            } else {
                category = nil
            }
            let matches = MegaEffectLibrary.search(query, category: category, limit: limit)
            let items: [[String: Any]] = matches.map { entry in
                [
                    "id": entry.id,
                    "name": entry.displayName,
                    "category": entry.category.rawValue,
                    "isMultiStage": entry.isMultiStage,
                    "stageCount": entry.stages.count
                ]
            }
            return [
                "totalLibraryCount": MegaEffectLibrary.totalCount,
                "results": items
            ]

        case "renderMetalEffect":
            guard let imageB64 = payload["imageBase64"] as? String,
                  let effectID = payload["effectID"] as? String,
                  let rawData = Data(base64Encoded: imageB64) else {
                throw OpenStarUIError.invalidPayload("Expected 'imageBase64' and 'effectID'.")
            }
            let timeSeconds = (payload["timeSeconds"] as? Double) ?? 0.25
            let mixOverride = payload["mix"] as? Double
            return try renderMetalEffectPreview(
                imageData: rawData,
                effectLibraryID: effectID,
                timeSeconds: timeSeconds,
                mixOverride: mixOverride
            )

        case "exportQRCard":
            let name = (payload["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (name?.isEmpty == false) ? (name ?? "OpenStar Preset") : "OpenStar Preset"
            let author = (payload["author"] as? String) ?? "OpenStar Creator"
            let rawIDs = (payload["effectIDs"] as? [String]) ?? []

            var instances: [EffectInstance] = []
            for id in rawIDs {
                let built = MegaEffectLibrary.instantiate(entryID: id, duration: MediaTime(seconds: 2.0))
                if !built.isEmpty {
                    instances.append(contentsOf: built)
                } else if let atomic = EffectIdentifier(rawValue: id) {
                    instances.append(EffectCatalog.makeInstance(of: atomic))
                }
            }
            if instances.isEmpty {
                instances.append(EffectCatalog.makeInstance(of: .dualKawaseGlow))
            }

            let preset = OpenStarQRPreset.effectChain(name: title, author: author, effects: instances)
            let card = try QRCardRenderer.renderPresetCard(for: preset)
            return [
                "qrString": card.encodeResult.qrString,
                "pngBase64": card.pngData.base64EncodedString(),
                "framedBytes": card.encodeResult.framedByteCount,
                "effectCount": instances.count
            ]

        case "decodeQR":
            let preset: OpenStarQRPreset
            if let qrString = payload["qrString"] as? String, !qrString.isEmpty {
                preset = try QRCodeCodec.decode(qrString)
            } else if let imageB64 = payload["imageBase64"] as? String,
                      let imgData = Data(base64Encoded: imageB64),
                      let found = try QRImageScanner.scan(imageData: imgData).first {
                preset = found
            } else {
                throw OpenStarUIError.invalidPayload("Provide 'qrString' or 'imageBase64'.")
            }

            let effectNames: [String]
            let effectIDs: [String]
            switch preset.body {
            case .effectChain(let list), .colorGrade(let list):
                effectNames = list.map { EffectCatalog.descriptor(for: $0.effectID).displayName }
                effectIDs = list.map { $0.effectID.rawValue }
            case .singleEffect(let fx):
                effectNames = [EffectCatalog.descriptor(for: fx.effectID).displayName]
                effectIDs = [fx.effectID.rawValue]
            case .multiLayer(let comp):
                let allFX = comp.layers.flatMap(\.effects)
                effectNames = allFX.map { EffectCatalog.descriptor(for: $0.effectID).displayName }
                effectIDs = allFX.map { $0.effectID.rawValue }
            default:
                effectNames = []
                effectIDs = []
            }

            return [
                "name": preset.name,
                "author": preset.author,
                "kind": preset.kind.rawValue,
                "badge": preset.kind.displayBadge,
                "effectCount": preset.metadata.effectCount,
                "layerCount": preset.metadata.layerCount,
                "effectIDs": effectIDs,
                "effectNames": effectNames
            ]

        case "listTemplates":
            let query = (payload["query"] as? String) ?? ""
            let list = MultiLayerTemplateLibrary.search(query)
            return [
                "totalCount": MultiLayerTemplateLibrary.totalCount,
                "templates": list.map { t in
                    [
                        "id": t.id,
                        "name": t.name,
                        "category": t.category.rawValue,
                        "summary": t.summary,
                        "durationSeconds": t.defaultDurationSeconds
                    ] as [String: Any]
                }
            ]

        case "exportTemplateQR":
            guard let templateID = payload["templateID"] as? String else {
                throw OpenStarUIError.invalidPayload("Expected 'templateID'.")
            }
            let headline = (payload["headlineText"] as? String) ?? "OPENSTAR"
            let card = try MultiLayerTemplateLibrary.exportTemplateAsQRCard(templateID: templateID, headlineText: headline)
            return [
                "qrString": card.encodeResult.qrString,
                "pngBase64": card.pngData.base64EncodedString(),
                "framedBytes": card.encodeResult.framedByteCount
            ]

        case "exportAnimatedGIF":
            guard let videoB64 = payload["videoBase64"] as? String,
                  let videoData = Data(base64Encoded: videoB64) else {
                throw OpenStarUIError.invalidPayload("Expected 'videoBase64'.")
            }
            let width = Swift.min(Swift.max((payload["width"] as? Int) ?? 320, 64), 720)
            let fps = Swift.min(Swift.max((payload["fps"] as? Double) ?? 12.0, 5.0), 30.0)
            let ext = (payload["sourceExtension"] as? String) ?? "mp4"

            let fm = FileManager.default
            let tempDir = fm.temporaryDirectory.appendingPathComponent("OpenStarWebGIF_\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tempDir) }

            let srcURL = tempDir.appendingPathComponent("input.\(ext)")
            let gifURL = tempDir.appendingPathComponent("export.gif")
            try videoData.write(to: srcURL, options: .atomic)

            let args = FFmpegPresets.animatedGIF(input: srcURL, output: gifURL, width: width, fps: fps)
            try await FFmpegEngine.runChecked(args)
            let gifData = try Data(contentsOf: gifURL)
            return [
                "fileName": "OpenStar.gif",
                "dataBase64": gifData.base64EncodedString(),
                "byteCount": gifData.count
            ]

        case "detectBeats":
            guard let audioB64 = payload["audioBase64"] as? String,
                  let audioData = Data(base64Encoded: audioB64) else {
                throw OpenStarUIError.invalidPayload("Expected 'audioBase64'.")
            }
            let ext = (payload["extension"] as? String) ?? "m4a"
            let fm = FileManager.default
            let tempDir = fm.temporaryDirectory.appendingPathComponent("OpenStarBeats_\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tempDir) }

            let srcURL = tempDir.appendingPathComponent("audio.\(ext)")
            try audioData.write(to: srcURL, options: .atomic)

            let wavURL: URL
            if ext.lowercased() == "wav" {
                wavURL = srcURL
            } else {
                wavURL = tempDir.appendingPathComponent("audio.wav")
                let args = FFmpegPresets.extractAudioWAV(input: srcURL, output: wavURL)
                try await FFmpegEngine.runChecked(args)
            }

            let (samples, sr) = try AudioWaveformAnalyzer.loadMonoPCM(from: wavURL)
            let beats = try AudioWaveformAnalyzer.detectBeatMarkers(samples: samples, sampleRate: sr)
            return [
                "bpm": beats.estimatedBPM ?? 0.0,
                "count": beats.markers.count,
                "times": beats.markers.map { $0.time.seconds }
            ]

        case "purgeCaches":
            purgeMemoryCaches()
            return ["purged": true]

        default:
            throw OpenStarUIError.unknownCommand(action)
        }
    }

    // MARK: - Live Metal GPU Single-Frame Effect Rendering

    private func renderMetalEffectPreview(
        imageData: Data,
        effectLibraryID: String,
        timeSeconds: Double,
        mixOverride: Double?
    ) throws -> [String: Any] {
        guard let uiImage = UIImage(data: imageData), let cgImage = uiImage.cgImage else {
            throw OpenStarUIError.invalidPayload("Unable to decode input image bytes.")
        }

        var stages = MegaEffectLibrary.instantiate(entryID: effectLibraryID, duration: MediaTime(seconds: 2.0))
        if stages.isEmpty, let atomic = EffectIdentifier(rawValue: effectLibraryID) {
            stages = [EffectCatalog.makeInstance(of: atomic)]
        }
        guard !stages.isEmpty else {
            throw OpenStarUIError.invalidPayload("Unknown effect ID '\(effectLibraryID)'.")
        }
        if let mixOverride {
            let clamped = min(max(mixOverride, 0.0), 1.0)
            for idx in stages.indices {
                stages[idx].mix = AnimatableProperty(baseValue: clamped)
            }
        }

        let inputTex = try frameCache.uploadCGImageToPrivateTexture(cgImage)
        let width = inputTex.width
        let height = inputTex.height
        let outA = try renderStack.textureCache.makeRenderTarget(width: width, height: height, pixelFormat: .bgra8Unorm)
        let outB = try renderStack.textureCache.makeRenderTarget(width: width, height: height, pixelFormat: .bgra8Unorm)

        let readDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        readDesc.storageMode = .shared
        readDesc.usage = [.shaderRead]
        guard let staging = renderStack.deviceContext.device.makeTexture(descriptor: readDesc),
              let cmd = renderStack.deviceContext.commandQueue.makeCommandBuffer() else {
            throw OpenStarUIError.metalRenderUnavailable("Failed to allocate Metal readback buffer.")
        }

        var currentIn: any MTLTexture = inputTex
        var currentOut: any MTLTexture = outA
        var altOut: any MTLTexture = outB
        let time = MediaTime(seconds: max(0.0, timeSeconds))

        for fx in stages {
            try renderStack.effectPipeline.apply(
                effect: fx,
                input: currentIn,
                output: currentOut,
                time: time,
                commandBuffer: cmd,
                auxiliaryTextures: [:]
            )
            currentIn = currentOut
            swap(&currentOut, &altOut)
        }

        guard let blit = cmd.makeBlitCommandEncoder() else {
            throw OpenStarUIError.metalRenderUnavailable("Failed to create blit encoder.")
        }
        blit.copy(
            from: currentIn,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: staging,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        let bytesPerRow = width * 4
        var bgra = [UInt8](repeating: 0, count: bytesPerRow * height)
        staging.getBytes(&bgra, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let data = Data(bgra)
        guard let provider = CGDataProvider(data: data as CFData),
              let outCG = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ),
              let jpeg = UIImage(cgImage: outCG).jpegData(compressionQuality: 0.9) else {
            throw OpenStarUIError.metalRenderUnavailable("Failed to encode rendered Metal preview.")
        }

        return [
            "dataURL": "data:image/jpeg;base64," + jpeg.base64EncodedString(),
            "width": width,
            "height": height,
            "stageCount": stages.count
        ]
    }
}
