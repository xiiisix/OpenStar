import Foundation
import Metal
import XCTest
import OpenStarAudio
import OpenStarCore
import OpenStarFFmpeg
import OpenStarMetal
import OpenStarQR
import OpenStarStudio

final class Phase12ChoreographyTemplatesAndBatchTests: XCTestCase {

    func testBeatAutoEditVelocityChoreographyAndMontage() {
        let duration = MediaTime(seconds: 4.0)
        let beats: [BeatMarker] = [
            BeatMarker(time: MediaTime(seconds: 0.5), label: "1", strength: 0.9),
            BeatMarker(time: MediaTime(seconds: 1.0), label: "2", strength: 0.85),
            BeatMarker(time: MediaTime(seconds: 1.5), label: "3", strength: 0.95),
            BeatMarker(time: MediaTime(seconds: 2.0), label: "4", strength: 0.8),
            BeatMarker(time: MediaTime(seconds: 3.0), label: "5", strength: 0.9)
        ]

        // Every velocity edit archetype generates a valid multi-point enabled curve
        for style in VelocityEditStyle.allCases {
            let curve = BeatAutoEditEngine.generateVelocityCurve(
                beatMarkers: beats,
                clipDuration: duration,
                style: style
            )
            XCTAssertTrue(curve.isEnabled)
            XCTAssertGreaterThanOrEqual(curve.points.count, 5)
            for pt in curve.points {
                XCTAssertGreaterThanOrEqual(pt.speedMultiplier, 0.0)
                XCTAssertLessThanOrEqual(pt.speedMultiplier, 8.0)
            }
        }

        // Beat choreography attaches keyframed transform + shader FX hits
        var layer = Layer(
            name: "AMV Subject",
            kind: .generator(.gradient(GradientSpec())),
            timeRange: MediaTimeRange(start: .zero, duration: duration)
        )
        let hitCount = BeatAutoEditEngine.applyBeatChoreography(
            to: &layer,
            beatMarkers: beats,
            style: .amvFullCombo,
            intensity: 1.2
        )
        XCTAssertEqual(hitCount, 5)
        XCTAssertGreaterThanOrEqual(layer.transform.scaleX.keyframes.count, 10)
        XCTAssertEqual(layer.effects.count, 3) // cameraShake + beatFlashStrobe + rgbSplitChromatic

        // Beat-synced montage builder
        let assets = [AssetID(), AssetID(), AssetID()]
        let montage = BeatAutoEditEngine.buildBeatSyncedMontage(
            assetIDs: assets,
            beatMarkers: beats,
            totalDuration: duration
        )
        XCTAssertEqual(montage.count, 6)
        XCTAssertNotNil(montage[0].transitionOut)
        XCTAssertNil(montage.last?.transitionOut)
    }

    func testMultiLayerTemplateLibrary60PlusTemplatesGPURenderAndQRExport() throws {
        let all = MultiLayerTemplateLibrary.allTemplates
        XCTAssertGreaterThanOrEqual(all.count, 60)

        // All template IDs must be strictly unique and every category populated
        let uniqueIDs = Set(all.map(\.id))
        XCTAssertEqual(uniqueIDs.count, all.count)
        for category in StudioTemplateCategory.allCases {
            XCTAssertFalse(MultiLayerTemplateLibrary.templates(in: category).isEmpty, "Empty category \(category.rawValue)")
        }

        // Search works across tags/names
        XCTAssertFalse(MultiLayerTemplateLibrary.search("vhs").isEmpty)
        XCTAssertFalse(MultiLayerTemplateLibrary.search("bass", category: .audioReactive).isEmpty)

        // Live Metal GPU render test across one representative template from every category
        let stack = try OpenStarRenderStack()
        let target = try stack.textureCache.makeRenderTarget(width: 128, height: 128, pixelFormat: .bgra8Unorm)
        let canvas = CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 128, height: 128), frameRate: .fps30)

        for category in StudioTemplateCategory.allCases {
            let sample = try XCTUnwrap(MultiLayerTemplateLibrary.templates(in: category).first)
            let built = try XCTUnwrap(MultiLayerTemplateLibrary.instantiate(templateID: sample.id, headlineText: "STAR"))
            XCTAssertFalse(built.composition.layers.isEmpty)
            if category == .audioReactive {
                XCTAssertFalse(built.audioModifiers.isEmpty)
            }

            let cmd = try XCTUnwrap(stack.deviceContext.commandQueue.makeCommandBuffer())
            try stack.renderCompositionFrame(
                composition: built.composition,
                canvas: canvas,
                at: MediaTime(seconds: 0.25),
                into: target,
                commandBuffer: cmd
            )
            cmd.commit()
            cmd.waitUntilCompleted()
            XCTAssertNil(cmd.error, "GPU render error on template \(sample.id)")
        }

        // Shareable OSQR1 QR Card round-trip on a built-in template
        let card = try MultiLayerTemplateLibrary.exportTemplateAsQRCard(templateID: "tpl.cam.zoom_in_punch")
        XCTAssertTrue(card.encodeResult.qrString.hasPrefix(OpenStarQRConstants.prefix))
        XCTAssertGreaterThan(card.pngData.count, 1_024)
        let decoded = try QRCodeCodec.decode(card.encodeResult.qrString)
        XCTAssertEqual(decoded.kind, .multiLayer)
    }

    func testThumbnailFilmstripAndGPUPosterGeneration() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)
        let thumbGen = ThumbnailStripGenerator(renderStack: stack)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarThumbTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let duration = MediaTime(seconds: 0.5)
        let canvas = CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 160, height: 160), frameRate: .fps30)
        let comp = MultiLayerComposition(name: "Poster Comp", duration: duration, layers: [
            Layer(name: "BG", zIndex: 0, kind: .generator(.gradient(GradientSpec())), timeRange: MediaTimeRange(start: .zero, duration: duration)),
            Layer(name: "Text", zIndex: 1, kind: .text3D(TypographySpec(text: "OPENSTAR", fontSize: AnimatableProperty(baseValue: 28.0))), timeRange: MediaTimeRange(start: .zero, duration: duration))
        ])

        // 1. Live GPU Poster JPEG render
        let posterURL = try thumbGen.saveProjectPoster(composition: comp, canvas: canvas, to: tempDir, at: .zero, maxEdge: 256)
        XCTAssertTrue(FileManager.default.fileExists(atPath: posterURL.path))
        let posterData = try Data(contentsOf: posterURL)
        XCTAssertGreaterThan(posterData.count, 1_024)

        // 2. Render short video and extract 4-frame filmstrip thumbnails
        let videoURL = tempDir.appendingPathComponent("strip_src.mov")
        _ = try await exporter.exportComposition(
            comp,
            canvas: canvas,
            settings: ExportSettings(resolutionPreset: .custom, frameRate: .fps30, codec: .h264, bitrateMbps: 8.0, includeAudio: false),
            to: videoURL
        )

        let strip = try thumbGen.generateFilmstrip(
            for: videoURL,
            range: MediaTimeRange(start: .zero, duration: duration),
            count: 4,
            maxSize: PixelSize(width: 80, height: 80)
        )
        XCTAssertEqual(strip.count, 4)
        for frame in strip {
            XCTAssertGreaterThan(frame.jpegData.count, 200)
        }
    }

    func testBatchMultiAspectExportQueueAndPortableBundleArchive() async throws {
        let stack = try OpenStarRenderStack()
        let exporter = OpenStarVideoExporter(renderStack: stack)
        let batchQueue = BatchExportQueue(exporter: exporter)
        let archiver = PortableBundleArchiver()

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarBatchBundle_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let duration = MediaTime(seconds: 0.3)
        let canvas = CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 160, height: 160), frameRate: .fps30)
        let comp = MultiLayerComposition(name: "Social Batch", duration: duration, layers: [
            Layer(name: "BG", zIndex: 0, kind: .generator(.gradient(GradientSpec())), timeRange: MediaTimeRange(start: .zero, duration: duration))
        ])

        // 1. Multi-format batch export (9:16 MP4 + 1:1 MP4 + Animated GIF)
        let jobs = BatchExportQueue.socialDeliveryJobs(
            outputDirectory: tempDir,
            baseName: "drop",
            videoResolution: .custom,
            frameRate: .fps30
        )
        let summary = try await batchQueue.runBatch(composition: comp, baseCanvas: canvas, jobs: jobs)
        XCTAssertEqual(summary.outcomes.count, 3)
        XCTAssertGreaterThan(summary.totalBytesWritten, 3_000)

        let verticalProbe = try await FFmpegEngine.probe(summary.outcomes[0].outputURL)
        XCTAssertGreaterThan(verticalProbe.videoStreams.first?.height ?? 0, verticalProbe.videoStreams.first?.width ?? 9999)

        let gifProbe = try await FFmpegEngine.probe(summary.outcomes[2].outputURL)
        XCTAssertEqual(gifProbe.videoStreams.first?.codecName, "gif")

        // 2. Portable .openstarpack archive export + SHA-256 verified import round-trip
        let srcProjectDir = tempDir.appendingPathComponent("SrcProject", isDirectory: true)
        let mediaDir = srcProjectDir.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)

        let sampleData = Data("OPENSTAR_LUT_PAYLOAD_12345".utf8)
        let lutRel = "Media/cinema.cube"
        try sampleData.write(to: srcProjectDir.appendingPathComponent(lutRel))

        var project = OpenStarProject(name: "AirDrop Edit", canvas: canvas)
        let lutAsset = MediaAsset(kind: .lut3D, relativePath: lutRel, originalFilename: "cinema.cube")
        project.registerAsset(lutAsset)

        let bundleURL = tempDir.appendingPathComponent("AirDropEdit.\(PortableProjectBundle.fileExtension)")
        let exportReport = try archiver.exportBundle(project: project, projectDirectory: srcProjectDir, to: bundleURL)
        XCTAssertEqual(exportReport.embeddedFileCount, 1)
        XCTAssertGreaterThan(exportReport.totalBundleBytes, 200)

        let importRoot = tempDir.appendingPathComponent("ImportedRoot", isDirectory: true)
        let imported = try archiver.importBundle(from: bundleURL, into: importRoot)
        XCTAssertNotEqual(imported.project.id, project.id)
        XCTAssertEqual(imported.project.name, "AirDrop Edit")
        XCTAssertEqual(imported.verifiedFileCount, 1)

        let restoredData = try Data(contentsOf: imported.directory.appendingPathComponent(lutRel))
        XCTAssertEqual(restoredData, sampleData)
    }

    @MainActor
    func testWorkspacePhase12TemplatesBeatChoreographyAndPoster() throws {
        let stack = try OpenStarRenderStack()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarP12WS_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = EditorWorkspaceStore(
            project: OpenStarProject(name: "P12 WS", canvas: CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 160, height: 160))),
            projectDirectory: tempDir,
            renderStack: stack
        )

        let applied = try store.applyMultiLayerTemplate(id: "tpl.audio.bass_scale_glow")
        XCTAssertEqual(applied.audioModifiers.count, 3)
        XCTAssertEqual(store.project.timeline.audioModifiers.count, 3)

        store.project.timeline.beatMarkers = [
            BeatMarker(time: MediaTime(seconds: 0.5), label: "1", strength: 0.9),
            BeatMarker(time: MediaTime(seconds: 1.0), label: "2", strength: 0.9)
        ]
        let hits = try store.applyBeatChoreographyToSelectedLayer(style: .zoomPump)
        XCTAssertEqual(hits, 2)

        let poster = try store.saveProjectPoster()
        XCTAssertTrue(FileManager.default.fileExists(atPath: poster.path))
    }
}
