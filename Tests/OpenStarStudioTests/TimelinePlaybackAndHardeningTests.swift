import Foundation
import Metal
import XCTest
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarQR
import OpenStarStudio

final class TimelinePlaybackAndHardeningTests: XCTestCase {

    func testVideoFrameSourceCacheDecodesVideoAndPhotoToMetalTexture() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)
        let cache = VideoFrameSourceCache(deviceContext: stack.deviceContext, maxEntries: 8)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarFrameCache_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Render a real 0.4s 160x160 video clip to disk
        let duration = MediaTime(seconds: 0.4)
        let comp = MultiLayerComposition(
            name: "Source Video",
            duration: duration,
            layers: [
                Layer(
                    name: "Gradient",
                    zIndex: 0,
                    kind: .generator(.gradient(GradientSpec())),
                    timeRange: MediaTimeRange(start: .zero, duration: duration)
                )
            ]
        )
        let canvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: 160, height: 160),
            frameRate: .fps30
        )
        let videoRel = "Media/clip.mov"
        let videoURL = tempDir.appendingPathComponent(videoRel)
        _ = try await exporter.exportComposition(
            comp,
            canvas: canvas,
            settings: ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 8.0, includeAudio: false),
            to: videoURL
        )

        // 2. Write a real PNG photo file using QRCardRenderer
        let qrPreset = OpenStarQRPreset.effectChain(name: "Photo Check", effects: [EffectCatalog.makeInstance(of: .cameraShake)])
        let card = try QRCardRenderer.renderPresetCard(for: qrPreset)
        let photoRel = "Media/card.png"
        let photoURL = tempDir.appendingPathComponent(photoRel)
        try card.pngData.write(to: photoURL)

        let videoAsset = MediaAsset(kind: .video, relativePath: videoRel, originalFilename: "clip.mov", pixelSize: PixelSize(width: 160, height: 160), duration: duration, frameRate: .fps30)
        let photoAsset = MediaAsset(kind: .photo, relativePath: photoRel, originalFilename: "card.png")
        var project = OpenStarProject(name: "Cache Test", canvas: canvas)
        project.registerAsset(videoAsset)
        project.registerAsset(photoAsset)

        // Decode frames and confirm LRU caching
        let tex0 = try cache.texture(for: videoAsset.id, in: project, projectDirectory: tempDir, at: .zero, frameRate: .fps30)
        XCTAssertEqual(tex0?.width, 160)
        XCTAssertEqual(tex0?.height, 160)
        XCTAssertEqual(cache.cachedCount, 1)

        // Second lookup at same frame hits cache without growing entry count
        let tex0Again = try cache.texture(for: videoAsset.id, in: project, projectDirectory: tempDir, at: .zero, frameRate: .fps30)
        XCTAssertEqual(tex0Again?.width, 160)
        XCTAssertEqual(cache.cachedCount, 1)

        // Different frame + photo thumbnail populate cache
        let texMid = try cache.texture(for: videoAsset.id, in: project, projectDirectory: tempDir, at: MediaTime(seconds: 0.2), frameRate: .fps30)
        XCTAssertEqual(texMid?.width, 160)

        let photoTex = try cache.texture(
            for: photoAsset.id,
            in: project,
            projectDirectory: tempDir,
            at: .zero,
            maxSize: PixelSize(width: 180, height: 180)
        )
        XCTAssertNotNil(photoTex)
        XCTAssertLessThanOrEqual(photoTex?.width ?? 999, 180)
        XCTAssertEqual(cache.cachedCount, 3)

        // Memory pressure purge clears all cached textures
        cache.purgeCache()
        XCTAssertEqual(cache.cachedCount, 0)
    }

    func testFullMultiClipTimelineExportWithTransitionInlineFXAndMultiTrackAudio() async throws {
        let stack = try OpenStarRenderStack()
        let compExporter = OpenStarVideoExporter(renderStack: stack)
        let timelineExporter = TimelineCompositionExporter(renderStack: stack)
        let frameCache = VideoFrameSourceCache(deviceContext: stack.deviceContext, maxEntries: 16)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarTimelineExport_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let clipDur = MediaTime(seconds: 0.4)
        let canvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: 240, height: 240),
            frameRate: .fps30
        )

        // Render two distinct clips to disk (Cyan/Violet gradient vs Solid Neon Magenta)
        let clip1URL = tempDir.appendingPathComponent("Media/clip1.mov")
        let clip2URL = tempDir.appendingPathComponent("Media/clip2.mov")
        let bakeSettings = ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 8.0, includeAudio: false)

        _ = try await compExporter.exportComposition(
            MultiLayerComposition(name: "Clip 1", duration: clipDur, layers: [
                Layer(name: "Grad", zIndex: 0, kind: .generator(.gradient(GradientSpec())), timeRange: MediaTimeRange(start: .zero, duration: clipDur))
            ]),
            canvas: canvas,
            settings: bakeSettings,
            to: clip1URL
        )
        _ = try await compExporter.exportComposition(
            MultiLayerComposition(name: "Clip 2", duration: clipDur, layers: [
                Layer(name: "Magenta", zIndex: 0, kind: .generator(.solidColor(.neonMagenta)), timeRange: MediaTimeRange(start: .zero, duration: clipDur))
            ]),
            canvas: canvas,
            settings: bakeSettings,
            to: clip2URL
        )

        let asset1 = MediaAsset(kind: .video, relativePath: "Media/clip1.mov", originalFilename: "clip1.mov", pixelSize: PixelSize(width: 240, height: 240), duration: clipDur, frameRate: .fps30)
        let asset2 = MediaAsset(kind: .video, relativePath: "Media/clip2.mov", originalFilename: "clip2.mov", pixelSize: PixelSize(width: 240, height: 240), duration: clipDur, frameRate: .fps30)
        let audioAsset = MediaAsset(kind: .audio, relativePath: "Media/beat.wav", originalFilename: "beat.wav", duration: MediaTime(seconds: 0.8))

        let clip1 = TimelineClip(
            name: "Intro",
            sourceAssetID: asset1.id,
            timelineStart: .zero,
            sourceRange: MediaTimeRange(start: .zero, duration: clipDur),
            transitionOut: ClipTransition(kind: .zoomBlurWhip, duration: MediaTime(seconds: 0.2))
        )
        let clip2 = TimelineClip(
            name: "Drop",
            sourceAssetID: asset2.id,
            timelineStart: clipDur,
            sourceRange: MediaTimeRange(start: .zero, duration: clipDur),
            inlineEffects: [EffectCatalog.makeInstance(of: .rgbSplitChromatic)]
        )

        let musicTrack = AudioTrack(
            name: "Music",
            role: .music,
            clips: [
                AudioClip(
                    name: "Beat Loop",
                    assetID: audioAsset.id,
                    timelineStart: .zero,
                    sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 0.8)),
                    fadeInDuration: MediaTime(seconds: 0.05),
                    fadeOutDuration: MediaTime(seconds: 0.05)
                )
            ],
            effects: [
                AudioEffectInstance(kind: .bassBoost(gainDB: AnimatableProperty(baseValue: 4.0), cutoffHz: 120.0))
            ]
        )

        let timeline = Timeline(clips: [clip1, clip2], audioTracks: [musicTrack])
        var project = OpenStarProject(name: "Full Timeline Export", canvas: canvas, timeline: timeline)
        project.registerAsset(asset1)
        project.registerAsset(asset2)
        project.registerAsset(audioAsset)

        // Synthesize 0.8s stereo backing audio
        let sampleRate = 44_100.0
        let sampleCount = Int(sampleRate * 0.8)
        var left = [Float](repeating: 0.0, count: sampleCount)
        var right = [Float](repeating: 0.0, count: sampleCount)
        for i in 0..<sampleCount {
            let t = Double(i) / sampleRate
            left[i] = Float(sin(2.0 * Double.pi * 220.0 * t) * 0.45)
            right[i] = Float(sin(2.0 * Double.pi * 330.0 * t) * 0.45)
        }
        let audioBuffer = StereoAudioBuffer(sampleRate: sampleRate, left: left, right: right)

        let finalURL = tempDir.appendingPathComponent("timeline_master.mp4")
        let immutableProject = project
        let report = try await timelineExporter.exportTimeline(
            timeline,
            canvas: canvas,
            settings: ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 8.0, includeAudio: true),
            to: finalURL,
            clipFrameProvider: { clip, sourceTime in
                try frameCache.texture(
                    for: clip.sourceAssetID,
                    in: immutableProject,
                    projectDirectory: tempDir,
                    at: sourceTime,
                    frameRate: .fps30
                )
            },
            audioAssetsByID: [audioAsset.id: audioBuffer]
        )

        XCTAssertEqual(report.frameCount, 24)
        XCTAssertTrue(report.hasAudioTrack)
        XCTAssertGreaterThan(report.fileSizeBytes, 2_048)

        let probe = try await FFmpegEngine.probe(finalURL)
        XCTAssertEqual(probe.videoStreams.count, 1)
        XCTAssertEqual(probe.videoStreams.first?.width, 240)
        XCTAssertEqual(probe.videoStreams.first?.height, 240)
        XCTAssertEqual(probe.audioStreams.count, 1)
        XCTAssertGreaterThan(probe.durationSeconds ?? 0.0, 0.65)
    }

    @MainActor
    func testWorkspaceHotSwapReBakeStaleClipsAndMemoryPurge() async throws {
        let stack = try OpenStarRenderStack()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarReBake_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let oldAsset = MediaAsset(kind: .photo, relativePath: "Media/a.png", originalFilename: "a.png")
        let newAsset = MediaAsset(kind: .photo, relativePath: "Media/b.png", originalFilename: "b.png")
        var project = OpenStarProject(
            name: "ReBake Test",
            canvas: CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 160, height: 160), frameRate: .fps30)
        )
        project.registerAsset(oldAsset)
        project.registerAsset(newAsset)

        let store = EditorWorkspaceStore(project: project, projectDirectory: tempDir, renderStack: stack)
        store.activeComposition.duration = MediaTime(seconds: 0.3)
        _ = store.addLayer(name: "Swappable", kind: .photo(assetID: oldAsset.id))

        let baked = try await store.bakeActiveComposition(sourceAssetID: oldAsset.id)
        XCTAssertEqual(baked.clip.bakeState, .fresh)

        // Replace Content marks the clip & recipe stale
        let invalidated = try store.replaceSelectedClipContent(oldAssetID: oldAsset.id, newAssetID: newAsset.id)
        XCTAssertEqual(invalidated.count, 1)
        XCTAssertEqual(store.project.timeline.clips.first?.bakeState, .stale)

        // One-tap Re-Bake restores .fresh state with a newly baked proxy on disk
        let reBaked = try await store.reBakeStaleClips()
        XCTAssertEqual(reBaked.count, 1)
        XCTAssertEqual(store.project.timeline.clips.first?.bakeState, .fresh)
        XCTAssertEqual(store.project.recipes[baked.recipe.id]?.bakeState, .fresh)
        let newBakedURL = tempDir.appendingPathComponent(reBaked[0].bakedAsset.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: newBakedURL.path))

        // Memory pressure purge clears GPU & frame caches cleanly
        store.purgeMemoryCaches()
        XCTAssertEqual(store.videoFrameCache.cachedCount, 0)
        XCTAssertEqual(store.renderStack.opticalFlowInterpolator.cachedEntryCount, 0)
        XCTAssertEqual(store.renderStack.rotoscopeSegmenter.cachedEntryCount, 0)
    }
}
