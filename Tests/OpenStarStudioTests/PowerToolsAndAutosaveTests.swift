import Foundation
import XCTest
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarMotion
import OpenStarShaders
import OpenStarStudio

final class PowerToolsAndAutosaveTests: XCTestCase {

    func testAutosaveWriteRecoverAndClearOnSave() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarAutosaveTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let autosave = AutosaveRecoveryManager(debounceIntervalSeconds: 0.1)
        XCTAssertNil(autosave.pendingRecoveryInfo(in: tempDir))

        let project = OpenStarProject(name: "Crash Protected Edit")
        let savedURL = try autosave.writeAutosaveNow(project, in: tempDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedURL.path))

        let info = autosave.pendingRecoveryInfo(in: tempDir)
        XCTAssertNotNil(info)
        XCTAssertGreaterThan(info?.fileSizeBytes ?? 0, 100)

        let recovered = try autosave.recoverAutosave(in: tempDir)
        XCTAssertEqual(recovered.name, "Crash Protected Edit")
        XCTAssertEqual(recovered.id, project.id)

        autosave.clearAutosave(in: tempDir)
        XCTAssertNil(autosave.pendingRecoveryInfo(in: tempDir))
    }

    func testCustomCubeLUTImportAndGPUCacheUpload() throws {
        let stack = try OpenStarRenderStack()
        let importer = CustomAssetImporter(renderStack: stack)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarLUTImport_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Write a minimal valid 2x2x2 .cube 3D LUT file
        let cubeText = """
        TITLE "Warm Cinema"
        LUT_3D_SIZE 2
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """
        let cubeSrc = tempDir.appendingPathComponent("warm_cinema.cube")
        try cubeText.write(to: cubeSrc, atomically: true, encoding: .utf8)

        var project = OpenStarProject(name: "LUT Project")
        let imported = try importer.importCubeLUT(from: cubeSrc, into: &project, projectDirectory: tempDir)

        XCTAssertEqual(imported.title, "Warm Cinema")
        XCTAssertEqual(imported.dimension, 2)
        XCTAssertEqual(imported.asset.kind, .lut3D)
        XCTAssertNotNil(project.assets[imported.asset.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported.fileURL.path))

        // Confirm LUT was uploaded directly to OpenStarEffectPipeline.lutCache
        let cacheEntry = try stack.effectPipeline.lutCache.entry(for: imported.asset.id)
        XCTAssertEqual(cacheEntry.lut.dimension, 2)
        XCTAssertEqual(cacheEntry.texture.width, 2)
        XCTAssertEqual(cacheEntry.texture.depth, 2)
    }

    func testFFmpegAudioSeparationReverseAndVelocityRetimedBake() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)
        let frameCache = VideoFrameSourceCache(deviceContext: stack.deviceContext)
        let processor = ClipMediaProcessor(renderStack: stack, frameCache: frameCache)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarClipProc_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Render a real 0.4s video clip with muxed 440Hz stereo audio
        let duration = MediaTime(seconds: 0.4)
        let canvas = CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 160, height: 160), frameRate: .fps30)
        let comp = MultiLayerComposition(name: "AV Source", duration: duration, layers: [
            Layer(name: "Grad", zIndex: 0, kind: .generator(.gradient(GradientSpec())), timeRange: MediaTimeRange(start: .zero, duration: duration))
        ])

        let sr = 44_100.0
        let sampleCount = Int(sr * 0.4)
        var tone = [Float](repeating: 0.0, count: sampleCount)
        for i in 0..<sampleCount {
            tone[i] = Float(sin(2.0 * Double.pi * 440.0 * Double(i) / sr) * 0.5)
        }
        let mix = StereoAudioBuffer(sampleRate: sr, mono: tone)

        let clipRel = "Media/clip_av.mp4"
        let clipURL = tempDir.appendingPathComponent(clipRel)
        _ = try await exporter.exportComposition(
            comp,
            canvas: canvas,
            settings: ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 8.0, includeAudio: true),
            to: clipURL,
            audioMix: mix
        )

        let asset = MediaAsset(kind: .video, relativePath: clipRel, originalFilename: "clip_av.mp4", pixelSize: PixelSize(width: 160, height: 160), duration: duration, frameRate: .fps30)
        let slowVelocity = VelocityCurve(
            isEnabled: true,
            interpolation: .frameBlend,
            points: [
                VelocityControlPoint(time: .zero, speedMultiplier: 0.5),
                VelocityControlPoint(time: MediaTime(seconds: 0.4), speedMultiplier: 0.5)
            ]
        )
        let clip = TimelineClip(
            name: "Main Clip",
            sourceAssetID: asset.id,
            timelineStart: .zero,
            sourceRange: MediaTimeRange(start: .zero, duration: duration),
            velocityCurve: slowVelocity
        )
        var project = OpenStarProject(name: "Proc Test", canvas: canvas, timeline: Timeline(clips: [clip]))
        project.registerAsset(asset)

        // 1. Extract Audio via FFmpeg 9.0.3
        let extracted = try await processor.extractAudioFromClip(clipID: clip.id, in: &project, projectDirectory: tempDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extracted.wavURL.path))
        XCTAssertTrue(project.timeline.clips[0].isMuted)
        XCTAssertEqual(project.timeline.audioTracks.first?.role, .extractedVideoAudio)
        XCTAssertEqual(extracted.audioClip.extractedFromClipID, clip.id)
        XCTAssertFalse(extracted.waveform.bins.isEmpty)

        // 2. Reverse Clip Media via FFmpeg 9.0.3
        let reversed = try await processor.reverseClipMedia(clipID: clip.id, in: &project, projectDirectory: tempDir, codec: .mpeg4)
        XCTAssertTrue(FileManager.default.fileExists(atPath: reversed.fileURL.path))
        XCTAssertEqual(reversed.updatedClip.directionMode, .reverse)
        XCTAssertEqual(reversed.updatedClip.bakeState, .fresh)
        let revProbe = try await FFmpegEngine.probe(reversed.fileURL)
        XCTAssertEqual(revProbe.videoStreams.count, 1)

        // 3. Bake Retimed Slow-Mo (0.5x) Proxy via GPU FrameBlend
        let slowReport = try await processor.bakeRetimedVelocityClip(
            clipID: clip.id,
            in: &project,
            projectDirectory: tempDir,
            outputSettings: ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 8.0, includeAudio: false)
        )
        XCTAssertGreaterThanOrEqual(slowReport.frameCount, 20)
        XCTAssertGreaterThan(slowReport.fileSizeBytes, 1_024)
        XCTAssertTrue(FileManager.default.fileExists(atPath: slowReport.outputURL.path))
    }

    @MainActor
    func testWorkspaceClipboardDuplicateBeatAutoSplitAndMerge() throws {
        let stack = try OpenStarRenderStack()
        let store = EditorWorkspaceStore(renderStack: stack)

        // Add FX, copy & duplicate layer, paste onto fresh layer (fresh UUIDs guaranteed!)
        let fxID = try XCTUnwrap(store.searchEffects(query: "glow", limit: 1).first?.id)
        _ = try store.applyLibraryEffect(id: fxID)
        let originalFXID = try XCTUnwrap(store.activeComposition.layers[0].effects.first?.id)

        try store.copySelectedLayerEffects()
        let dupLayer = try store.duplicateSelectedLayer()
        XCTAssertNotEqual(dupLayer.id, store.activeComposition.layers[0].id)
        XCTAssertNotEqual(dupLayer.effects.first?.id, originalFXID)

        let pastedCount = try store.pasteEffectsOntoSelectedLayer()
        XCTAssertGreaterThan(pastedCount, 0)
        XCTAssertEqual(store.activeComposition.layers[1].effects.count, dupLayer.effects.count + pastedCount)

        // Beat Auto-Split & Merge on Timeline
        let asset = MediaAsset(kind: .video, relativePath: "Media/a.mov", originalFilename: "a.mov", duration: MediaTime(seconds: 3.0))
        store.project.registerAsset(asset)
        let clip = TimelineClip(name: "Beat Clip", sourceAssetID: asset.id, timelineStart: .zero, sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 3.0)))
        store.project.timeline.clips = [clip]
        store.project.timeline.beatMarkers = [
            BeatMarker(time: MediaTime(seconds: 1.0), label: "1"),
            BeatMarker(time: MediaTime(seconds: 2.0), label: "2")
        ]
        store.selectedClipID = clip.id

        let segments = try store.autoSplitSelectedClipOnBeats()
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(store.project.timeline.clips.count, 3)

        let merged = try store.mergeTimelineClips(ids: segments.map(\.id))
        XCTAssertEqual(store.project.timeline.clips.count, 1)
        XCTAssertEqual(merged.sourceRange.duration.seconds, 3.0, accuracy: 0.05)
    }
}
