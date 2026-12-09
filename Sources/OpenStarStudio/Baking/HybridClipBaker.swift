import CryptoKit
import Foundation
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal

/// Result returned when Video Star's signature "Create / Bake" compiles a non-destructive
/// `BakeRecipe` into an instant-playback `.mov` proxy asset on disk.
public struct ClipBakeResult: Sendable, Equatable {
    public var clip: TimelineClip
    public var recipe: BakeRecipe
    public var bakedAsset: MediaAsset
    public var exportReport: ExportOutputReport

    public init(
        clip: TimelineClip,
        recipe: BakeRecipe,
        bakedAsset: MediaAsset,
        exportReport: ExportOutputReport
    ) {
        self.clip = clip
        self.recipe = recipe
        self.bakedAsset = bakedAsset
        self.exportReport = exportReport
    }
}

/// Result returned by universal media import (`AVFoundation`-native or `FFmpeg 9.0.3`-transcoded).
public struct MediaImportResult: Sendable, Equatable {
    public var asset: MediaAsset
    public var resolvedFileURL: URL
    public var transcodedViaFFmpeg: Bool
    public var probeInfo: MediaProbeInfo?

    public init(
        asset: MediaAsset,
        resolvedFileURL: URL,
        transcodedViaFFmpeg: Bool,
        probeInfo: MediaProbeInfo?
    ) {
        self.asset = asset
        self.resolvedFileURL = resolvedFileURL
        self.transcodedViaFFmpeg = transcodedViaFFmpeg
        self.probeInfo = probeInfo
    }
}

/// Orchestrates OpenStar's Hybrid Clip-Baking DAG (`Create / Bake`, `Edit -> Re-Effect`,
/// `Edit -> Re-Edit Multi-Layer`, `Replace Content ("Hot-Swap")`) and Universal FFmpeg Media Import.
public final class HybridClipBaker: @unchecked Sendable {
    public let exporter: OpenStarVideoExporter

    public init(exporter: OpenStarVideoExporter) {
        self.exporter = exporter
    }

    /// Computes a deterministic SHA-256 hex digest of any `Encodable` recipe or composition payload.
    public static func computeRecipeDigest<T: Encodable>(_ payload: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)
        let digest = SHA256.hash(data: data)
        return "sha256:" + digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Bakes a `MultiLayerComposition` into `Baked/<recipeID>.mov`, registers both the baked
    /// `MediaAsset` and non-destructive `BakeRecipe` in `project`, and returns an updated `TimelineClip`.
    public func bakeMultiLayer(
        composition: MultiLayerComposition,
        into project: inout OpenStarProject,
        projectDirectory: URL,
        timelineStart: MediaTime = .zero,
        sourceAssetID: AssetID,
        bakeSettings: ExportSettings = ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 20.0, includeAudio: false),
        frameSourceProvider: (@Sendable (MediaTime) throws -> LayerTextureSource)? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ClipBakeResult {
        let recipeID = RecipeID()
        let relativePath = "Baked/\(recipeID.rawValue.uuidString).mov"
        let outputURL = projectDirectory.appendingPathComponent(relativePath)

        let report = try await exporter.exportComposition(
            composition,
            canvas: project.canvas,
            settings: bakeSettings,
            to: outputURL,
            frameSourceProvider: frameSourceProvider,
            progress: progress
        )

        let digest = try Self.computeRecipeDigest(composition)
        let bakedAsset = MediaAsset(
            kind: .bakedClip,
            relativePath: relativePath,
            originalFilename: outputURL.lastPathComponent,
            pixelSize: report.pixelSize,
            duration: composition.duration,
            frameRate: report.frameRate,
            hasAlpha: report.codec.supportsAlphaChannel,
            sha256Hex: digest
        )

        let node = RecipeNode(
            label: composition.name,
            kind: .multiLayerComposite(composition: composition)
        )
        let recipe = BakeRecipe(
            id: recipeID,
            name: composition.name,
            outputNodeID: node.id,
            nodes: [node.id: node],
            bakedAssetID: bakedAsset.id,
            bakeState: .fresh,
            sourceDigest: digest
        )

        let clip = TimelineClip(
            name: composition.name,
            sourceAssetID: sourceAssetID,
            bakedAssetID: bakedAsset.id,
            recipeID: recipe.id,
            bakeState: .fresh,
            timelineStart: timelineStart,
            sourceRange: MediaTimeRange(start: .zero, duration: composition.duration)
        )

        project.registerAsset(bakedAsset)
        project.registerRecipe(recipe)
        project.timeline.clips.append(clip)

        return ClipBakeResult(
            clip: clip,
            recipe: recipe,
            bakedAsset: bakedAsset,
            exportReport: report
        )
    }

    /// Unbakes a clip's `BakeRecipe` for `Edit -> Re-Edit Multi-Layer`.
    public func unbakeMultiLayer(clipID: ClipID, in project: OpenStarProject) throws -> UnbakedMultiLayerContext {
        guard let clip = project.timeline.clips.first(where: { $0.id == clipID }),
              let recipeID = clip.recipeID,
              let recipe = project.recipes[recipeID] else {
            throw OpenStarStudioError.missingRecipeForClip(clipID)
        }
        return try DAGValidator.unbakeForReEditMultiLayer(recipe: recipe)
    }

    /// Unbakes a clip's `BakeRecipe` for `Edit -> Re-Effect`.
    public func unbakeEffects(clipID: ClipID, in project: OpenStarProject) throws -> UnbakedEffectContext {
        guard let clip = project.timeline.clips.first(where: { $0.id == clipID }),
              let recipeID = clip.recipeID,
              let recipe = project.recipes[recipeID] else {
            throw OpenStarStudioError.missingRecipeForClip(clipID)
        }
        return try DAGValidator.unbakeForReEffect(recipe: recipe)
    }

    /// Performs Video Star's **Replace Content ("Hot-Swap")**, swapping `oldAssetID -> newAssetID`
    /// while preserving all keyframes, masks, effects, and marking affected recipes `.stale`.
    @discardableResult
    public func hotSwapContent(
        in project: inout OpenStarProject,
        clipID: ClipID,
        oldAssetID: AssetID,
        newAssetID: AssetID
    ) throws -> [RecipeID] {
        try DAGValidator.replaceContent(
            in: &project,
            clipID: clipID,
            oldAssetID: oldAssetID,
            newAssetID: newAssetID
        )
    }

    /// Imports ANY media file into `project`: copies Apple-native containers directly, or
    /// automatically converts MKV / WebM / AVI / FLV / OGG containers into an editing proxy
    /// using bundled **FFmpeg 9.0.3 (LGPL)**.
    public func importUniversalMedia(
        from sourceURL: URL,
        into project: inout OpenStarProject,
        projectDirectory: URL,
        proxyCodec: FFmpegVideoCodec = .mpeg4
    ) async throws -> MediaImportResult {
        let ext = sourceURL.pathExtension.lowercased()
        let fm = FileManager.default
        let mediaDir = projectDirectory.appendingPathComponent("Media", isDirectory: true)
        try fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "webp"]
        let audioExts: Set<String> = ["m4a", "wav", "mp3", "aac", "aiff", "caf"]
        let nativeVideoExts: Set<String> = ["mov", "mp4", "m4v"]

        if imageExts.contains(ext) {
            let destName = "\(UUID().uuidString).\(ext)"
            let destURL = mediaDir.appendingPathComponent(destName)
            try fm.copyItem(at: sourceURL, to: destURL)
            let asset = MediaAsset(
                kind: .photo,
                relativePath: "Media/\(destName)",
                originalFilename: sourceURL.lastPathComponent,
                hasAlpha: ext == "png" || ext == "webp"
            )
            project.registerAsset(asset)
            return MediaImportResult(asset: asset, resolvedFileURL: destURL, transcodedViaFFmpeg: false, probeInfo: nil)
        }

        let probe = try await FFmpegEngine.probe(sourceURL)
        let hasVideo = !probe.videoStreams.isEmpty
        let hasAudio = !probe.audioStreams.isEmpty

        if !hasVideo && hasAudio {
            let destName = "\(UUID().uuidString).wav"
            let destURL = mediaDir.appendingPathComponent(destName)
            let transcoded: Bool
            if audioExts.contains(ext) {
                let copyName = "\(UUID().uuidString).\(ext)"
                let copyURL = mediaDir.appendingPathComponent(copyName)
                try fm.copyItem(at: sourceURL, to: copyURL)
                let asset = MediaAsset(
                    kind: .audio,
                    relativePath: "Media/\(copyName)",
                    originalFilename: sourceURL.lastPathComponent,
                    duration: probe.durationSeconds.map { MediaTime(seconds: $0) }
                )
                project.registerAsset(asset)
                return MediaImportResult(asset: asset, resolvedFileURL: copyURL, transcodedViaFFmpeg: false, probeInfo: probe)
            } else {
                let args = FFmpegPresets.extractAudioWAV(input: sourceURL, output: destURL)
                try await FFmpegEngine.runChecked(args)
                transcoded = true
            }
            let asset = MediaAsset(
                kind: .audio,
                relativePath: "Media/\(destName)",
                originalFilename: sourceURL.lastPathComponent,
                duration: probe.durationSeconds.map { MediaTime(seconds: $0) }
            )
            project.registerAsset(asset)
            return MediaImportResult(asset: asset, resolvedFileURL: destURL, transcodedViaFFmpeg: transcoded, probeInfo: probe)
        }

        guard let videoStream = probe.videoStreams.first else {
            throw OpenStarStudioError.unsupportedMediaImport(sourceURL.path)
        }

        let destURL: URL
        let relPath: String
        let didTranscode: Bool

        if nativeVideoExts.contains(ext) {
            let name = "\(UUID().uuidString).\(ext)"
            destURL = mediaDir.appendingPathComponent(name)
            relPath = "Media/\(name)"
            try fm.copyItem(at: sourceURL, to: destURL)
            didTranscode = false
        } else {
            let name = "\(UUID().uuidString)_proxy.mp4"
            destURL = mediaDir.appendingPathComponent(name)
            relPath = "Media/\(name)"
            let shortEdge = Swift.min(videoStream.width ?? 1080, videoStream.height ?? 1080)
            let args = FFmpegPresets.editingProxy(
                input: sourceURL,
                output: destURL,
                shortEdge: Swift.max(160, Swift.min(1080, shortEdge)),
                fps: videoStream.frameRate ?? 30.0,
                codec: proxyCodec,
                megabitsPerSecond: 14.0
            )
            try await FFmpegEngine.runChecked(args)
            didTranscode = true
        }

        let finalProbe = didTranscode ? (try? await FFmpegEngine.probe(destURL)) ?? probe : probe
        let finalVideo = finalProbe.videoStreams.first ?? videoStream
        let pixelSize = PixelSize(
            width: Swift.max(2, finalVideo.width ?? 1080),
            height: Swift.max(2, finalVideo.height ?? 1920)
        )

        let asset = MediaAsset(
            kind: .video,
            relativePath: relPath,
            originalFilename: sourceURL.lastPathComponent,
            pixelSize: pixelSize,
            duration: finalProbe.durationSeconds.map { MediaTime(seconds: $0) },
            frameRate: Self.nearestFrameRate(to: finalVideo.frameRate ?? 30.0)
        )
        project.registerAsset(asset)

        return MediaImportResult(
            asset: asset,
            resolvedFileURL: destURL,
            transcodedViaFFmpeg: didTranscode,
            probeInfo: finalProbe
        )
    }

    private static func nearestFrameRate(to fps: Double) -> FrameRate {
        FrameRate.allCases.min { abs($0.framesPerSecond - fps) < abs($1.framesPerSecond - fps) } ?? .fps30
    }
}
