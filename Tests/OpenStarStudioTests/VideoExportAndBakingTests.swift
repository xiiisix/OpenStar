import AVFoundation
import Foundation
import Metal
import XCTest
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarStudio

final class VideoExportAndBakingTests: XCTestCase {

    func testResolvedOutputSizeAndCodecSettings() {
        let portraitCanvas = CanvasSettings(
            aspectRatio: .portrait9x16,
            resolution: PixelSize(width: 240, height: 320),
            frameRate: .fps60
        )

        let p720 = OpenStarVideoExporter.resolvedOutputSize(
            canvas: portraitCanvas,
            settings: ExportSettings(resolutionPreset: .p720)
        )
        XCTAssertEqual(p720.width, 720)
        XCTAssertEqual(p720.height, 1280)

        let p1080 = OpenStarVideoExporter.resolvedOutputSize(
            canvas: portraitCanvas,
            settings: ExportSettings(resolutionPreset: .p1080)
        )
        XCTAssertEqual(p1080.width, 1080)
        XCTAssertEqual(p1080.height, 1920)

        let custom = OpenStarVideoExporter.resolvedOutputSize(
            canvas: portraitCanvas,
            settings: ExportSettings(resolutionPreset: .custom)
        )
        XCTAssertEqual(custom.width, 240)
        XCTAssertEqual(custom.height, 320)

        for codec in ExportCodec.allCases {
            let settings = ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: codec, bitrateMbps: 24.0)
            let dict = OpenStarVideoExporter.videoOutputSettings(pixelSize: PixelSize(width: 241, height: 321), settings: settings)
            // Must round down to even dimensions
            XCTAssertEqual(dict[AVVideoWidthKey] as? Int, 240)
            XCTAssertEqual(dict[AVVideoHeightKey] as? Int, 320)
            XCTAssertNotNil(dict[AVVideoCodecKey])
        }
    }

    func testMetalGPUExportCompositionWithAudioMuxing() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarExportTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let duration = MediaTime(seconds: 0.5)
        let bgLayer = Layer(
            name: "Neon Gradient",
            zIndex: 0,
            kind: .generator(.gradient(GradientSpec())),
            timeRange: MediaTimeRange(start: .zero, duration: duration),
            effects: [EffectCatalog.makeInstance(of: .dualKawaseGlow)]
        )
        let textLayer = Layer(
            name: "Title 3D",
            zIndex: 1,
            kind: .text3D(TypographySpec(
                text: "OPENSTAR",
                fontName: "HelveticaNeue-Bold",
                fontSize: AnimatableProperty(baseValue: 36.0),
                fill: .solid(.white),
                extrusionDepth3D: 3.0
            )),
            timeRange: MediaTimeRange(start: .zero, duration: duration)
        )
        let stroke = PaintStroke(
            brushStyle: .glowingNeon,
            color: .white,
            glowColor: .neonMagenta,
            glowRadius: 0.03,
            lineWidth: 0.015,
            points: [
                PaintControlPoint(position: NormalizedPoint(x: 0.15, y: 0.7)),
                PaintControlPoint(position: NormalizedPoint(x: 0.5, y: 0.65)),
                PaintControlPoint(position: NormalizedPoint(x: 0.85, y: 0.72))
            ]
        )
        let paintLayer = Layer(
            name: "Scribble",
            zIndex: 2,
            kind: .neonPaint(NeonPaintSpec(strokes: [stroke])),
            timeRange: MediaTimeRange(start: .zero, duration: duration)
        )

        let composition = MultiLayerComposition(
            name: "GPU Export Comp",
            duration: duration,
            layers: [bgLayer, textLayer, paintLayer]
        )
        let canvas = CanvasSettings(
            aspectRatio: .custom(width: 240, height: 320),
            resolution: PixelSize(width: 240, height: 320),
            frameRate: .fps30
        )

        // Synthesize 0.5s stereo 440Hz sine wave audio buffer
        let sampleRate = 44_100.0
        let sampleCount = Int(sampleRate * 0.5)
        var left = [Float](repeating: 0.0, count: sampleCount)
        var right = [Float](repeating: 0.0, count: sampleCount)
        for i in 0..<sampleCount {
            let t = Double(i) / sampleRate
            left[i] = Float(sin(2.0 * Double.pi * 440.0 * t) * 0.4)
            right[i] = Float(sin(2.0 * Double.pi * 660.0 * t) * 0.4)
        }
        let audioMix = StereoAudioBuffer(sampleRate: sampleRate, left: left, right: right)

        let outputURL = tempDir.appendingPathComponent("final_export.mp4")
        let settings = ExportSettings(
            resolutionPreset: .custom,
            frameRate: .fps30,
            codec: .h264,
            bitrateMbps: 8.0,
            includeAudio: true
        )

        let report = try await exporter.exportComposition(
            composition,
            canvas: canvas,
            settings: settings,
            to: outputURL,
            audioMix: audioMix
        )

        XCTAssertEqual(report.frameCount, 15)
        XCTAssertEqual(report.pixelSize, PixelSize(width: 240, height: 320))
        XCTAssertTrue(report.hasAudioTrack)
        XCTAssertGreaterThan(report.fileSizeBytes, 1_024)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))

        // Probe the exported MP4 with bundled FFmpeg 9.0.3
        let probe = try await FFmpegEngine.probe(outputURL)
        XCTAssertEqual(probe.videoStreams.count, 1)
        XCTAssertEqual(probe.videoStreams.first?.width, 240)
        XCTAssertEqual(probe.videoStreams.first?.height, 320)
        XCTAssertEqual(probe.audioStreams.count, 1)
        XCTAssertGreaterThan(probe.durationSeconds ?? 0.0, 0.35)
    }

    func testExportAnimatedGIF() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarGIFTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let duration = MediaTime(seconds: 0.4)
        let composition = MultiLayerComposition(
            name: "GIF Loop",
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

        let gifURL = tempDir.appendingPathComponent("loop.gif")
        let renderedURL = try await exporter.exportAnimatedGIF(
            composition,
            canvas: canvas,
            to: gifURL,
            width: 120,
            fps: 10.0
        )

        XCTAssertEqual(renderedURL, gifURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: gifURL.path))

        let probe = try await FFmpegEngine.probe(gifURL)
        XCTAssertEqual(probe.videoStreams.first?.codecName, "gif")
        XCTAssertEqual(probe.videoStreams.first?.width, 120)
    }

    func testHybridClipBakingUnbakeAndHotSwap() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)
        let baker = HybridClipBaker(exporter: exporter)

        let projectDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarBakeTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: projectDir) }

        let oldAsset = MediaAsset(
            kind: .photo,
            relativePath: "Media/original.png",
            originalFilename: "original.png",
            pixelSize: PixelSize(width: 160, height: 160)
        )
        let newAsset = MediaAsset(
            kind: .photo,
            relativePath: "Media/replacement.png",
            originalFilename: "replacement.png",
            pixelSize: PixelSize(width: 160, height: 160)
        )

        var project = OpenStarProject(
            name: "Bake Test Project",
            canvas: CanvasSettings(
                aspectRatio: .square1x1,
                resolution: PixelSize(width: 160, height: 160),
                frameRate: .fps30
            )
        )
        project.registerAsset(oldAsset)
        project.registerAsset(newAsset)

        let duration = MediaTime(seconds: 0.3)
        let animatedOpacity = AnimatableProperty<Double>(
            baseValue: 0.5,
            keyframes: [
                Keyframe(time: .zero, value: 0.2, easingOut: .cubicBezier(.easeInOut)),
                Keyframe(time: duration, value: 1.0, easingOut: .linear)
            ]
        )
        let composition = MultiLayerComposition(
            name: "Swappable ML",
            duration: duration,
            layers: [
                Layer(
                    name: "BG",
                    zIndex: 0,
                    kind: .generator(.gradient(GradientSpec())),
                    timeRange: MediaTimeRange(start: .zero, duration: duration)
                ),
                Layer(
                    name: "Subject Photo",
                    zIndex: 1,
                    kind: .photo(assetID: oldAsset.id),
                    timeRange: MediaTimeRange(start: .zero, duration: duration),
                    opacity: animatedOpacity,
                    effects: [EffectCatalog.makeInstance(of: .rgbSplitChromatic)]
                )
            ]
        )

        let bakeResult = try await baker.bakeMultiLayer(
            composition: composition,
            into: &project,
            projectDirectory: projectDir,
            sourceAssetID: oldAsset.id
        )

        XCTAssertEqual(bakeResult.clip.bakeState, .fresh)
        XCTAssertEqual(bakeResult.recipe.bakeState, .fresh)
        XCTAssertTrue(bakeResult.bakedAsset.sha256Hex?.hasPrefix("sha256:") == true)
        let bakedFileURL = projectDir.appendingPathComponent(bakeResult.bakedAsset.relativePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bakedFileURL.path))

        // Edit -> Re-Edit Multi-Layer unbake check
        let unbakedBefore = try baker.unbakeMultiLayer(clipID: bakeResult.clip.id, in: project)
        XCTAssertEqual(unbakedBefore.composition.layers.count, 2)
        XCTAssertEqual(unbakedBefore.composition.layers[1].effects.count, 1)

        // Replace Content ("Hot-Swap") oldAsset -> newAsset
        let staleRecipes = try baker.hotSwapContent(
            in: &project,
            clipID: bakeResult.clip.id,
            oldAssetID: oldAsset.id,
            newAssetID: newAsset.id
        )
        XCTAssertEqual(staleRecipes, [bakeResult.recipe.id])
        XCTAssertEqual(project.recipes[bakeResult.recipe.id]?.bakeState, .stale)
        XCTAssertEqual(project.timeline.clips.first?.bakeState, .stale)
        XCTAssertEqual(project.timeline.clips.first?.sourceAssetID, newAsset.id)

        // Unbake again and confirm hot-swap replaced the asset while preserving keyframes & FX
        let unbakedAfter = try baker.unbakeMultiLayer(clipID: bakeResult.clip.id, in: project)
        if case .photo(let swappedID) = unbakedAfter.composition.layers[1].kind {
            XCTAssertEqual(swappedID, newAsset.id)
        } else {
            XCTFail("Expected .photo layer after Hot-Swap.")
        }
        XCTAssertEqual(unbakedAfter.composition.layers[1].opacity.keyframes.count, 2)
        XCTAssertEqual(unbakedAfter.composition.layers[1].effects.count, 1)
    }

    func testUniversalMediaImportMKVTranscodeViaFFmpeg() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)
        let baker = HybridClipBaker(exporter: exporter)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarImportMKV_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Generate a real Matroska (.mkv) input file using bundled FFmpeg 9.0.3
        let mkvURL = tempDir.appendingPathComponent("source_clip.mkv")
        let synthArgs = FFmpegCommandBuilder()
            .lavfiInput("testsrc=duration=0.4:size=320x240:rate=30")
            .videoCodec(.mpeg4)
            .pixelFormat("yuv420p")
            .output(mkvURL)
        try await FFmpegEngine.runChecked(synthArgs)

        var project = OpenStarProject(name: "Import MKV Project")
        let imported = try await baker.importUniversalMedia(
            from: mkvURL,
            into: &project,
            projectDirectory: tempDir,
            proxyCodec: .mpeg4
        )

        XCTAssertTrue(imported.transcodedViaFFmpeg)
        XCTAssertEqual(imported.resolvedFileURL.pathExtension.lowercased(), "mp4")
        XCTAssertEqual(imported.asset.kind, .video)
        XCTAssertNotNil(project.assets[imported.asset.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported.resolvedFileURL.path))

        let proxyProbe = try await FFmpegEngine.probe(imported.resolvedFileURL)
        XCTAssertEqual(proxyProbe.videoStreams.count, 1)
        XCTAssertEqual(proxyProbe.videoStreams.first?.width, 320)
        XCTAssertEqual(proxyProbe.videoStreams.first?.height, 240)
    }
}
