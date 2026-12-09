import Foundation
import Metal
import XCTest
import OpenStarAudio
import OpenStarCore
import OpenStarMetal
import OpenStarStudio
import OpenStarVision

final class PlaybackVoiceoverAndProjectPackageTests: XCTestCase {

    @MainActor
    func testStudioPlaybackEngineClockLoopSpeedAndGPURender() throws {
        let stack = try OpenStarRenderStack()
        let playback = StudioPlaybackEngine(renderStack: stack)
        playback.duration = MediaTime(seconds: 2.0)
        playback.frameRate = .fps30
        playback.loopRange = MediaTimeRange(start: MediaTime(seconds: 0.5), end: MediaTime(seconds: 1.5))
        playback.isLooping = true
        playback.playbackRate = 2.0

        playback.play()
        XCTAssertTrue(playback.isPlaying)
        // Starting from 0.0s with loopRange [0.5, 1.5] snaps into loop start
        XCTAssertEqual(playback.currentTime.seconds, 0.5, accuracy: 1e-3)

        // Advance 0.25s at 2.0x speed -> +0.5s => 1.0s
        let t1 = playback.advanceClock(deltaSeconds: 0.25)
        XCTAssertEqual(t1.seconds, 1.0, accuracy: 1e-3)

        // Advance 0.15s at 4.0x speed -> +0.6s => 1.6s wraps past 1.5s back to 0.6s
        playback.playbackRate = 4.0
        let t2 = playback.advanceClock(deltaSeconds: 0.15)
        XCTAssertEqual(t2.seconds, 0.6, accuracy: 1e-2)

        // Non-looping stops cleanly at loop end
        playback.isLooping = false
        playback.playbackRate = 4.0
        _ = playback.advanceClock(deltaSeconds: 0.25) // +1.0s => hits 1.5s end
        XCTAssertFalse(playback.isPlaying)
        XCTAssertEqual(playback.currentTime.seconds, 1.5, accuracy: 1e-3)

        // Frame step & seek
        playback.seek(to: MediaTime(seconds: 0.2))
        playback.stepFrame(delta: 3)
        XCTAssertEqual(playback.currentTime.seconds, 0.3, accuracy: 1e-2)

        // Live GPU rendering in both .multiLayer and .timeline modes
        let targetTex = try stack.textureCache.makeRenderTarget(width: 128, height: 128, pixelFormat: .bgra8Unorm)
        let project = OpenStarProject(
            name: "Playback Render Test",
            canvas: CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 128, height: 128), frameRate: .fps30)
        )
        let comp = MultiLayerComposition(
            name: "ML",
            duration: MediaTime(seconds: 2.0),
            layers: [
                Layer(name: "BG", zIndex: 0, kind: .generator(.gradient(GradientSpec())))
            ]
        )

        playback.mode = .multiLayer
        let cmd1 = try XCTUnwrap(stack.deviceContext.commandQueue.makeCommandBuffer())
        try playback.renderCurrentFrame(project: project, activeComposition: comp, into: targetTex, commandBuffer: cmd1)
        cmd1.commit()
        cmd1.waitUntilCompleted()
        XCTAssertNil(cmd1.error)

        playback.mode = .timeline
        let cmd2 = try XCTUnwrap(stack.deviceContext.commandQueue.makeCommandBuffer())
        try playback.renderCurrentFrame(project: project, activeComposition: comp, into: targetTex, commandBuffer: cmd2)
        cmd2.commit()
        cmd2.waitUntilCompleted()
        XCTAssertNil(cmd2.error)
    }

    func testVoiceoverMeteringAndFinalizeRecordingRoundTrip() throws {
        // Silence & half-scale sine meter accuracy
        let emptyMeter = VoiceoverRecorderEngine.computeMeter(for: [])
        XCTAssertEqual(emptyMeter.peakDecibels, -80.0, accuracy: 1e-3)

        let sampleRate = 44_100.0
        let count = Int(sampleRate * 0.4)
        var mono = [Float](repeating: 0.0, count: count)
        for i in 0..<count {
            mono[i] = Float(sin(2.0 * Double.pi * 440.0 * Double(i) / sampleRate) * 0.5)
        }
        let meter = VoiceoverRecorderEngine.computeMeter(for: mono)
        XCTAssertEqual(meter.peakLinear, 0.5, accuracy: 0.01)
        XCTAssertEqual(meter.peakDecibels, -6.02, accuracy: 0.25)
        XCTAssertGreaterThan(meter.rmsLinear, 0.3)

        let projectDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarVOTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: projectDir) }

        var project = OpenStarProject(name: "VO Project")
        let take1 = try VoiceoverRecorderEngine.finalizeRecording(
            monoSamples: mono,
            sampleRate: sampleRate,
            timelineStart: MediaTime(seconds: 0.5),
            into: &project,
            projectDirectory: projectDir,
            clipName: "Take 1"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: take1.fileURL.path))
        XCTAssertEqual(take1.durationSeconds, 0.4, accuracy: 0.01)
        XCTAssertTrue(take1.audioClip.isVoiceover)
        XCTAssertEqual(project.timeline.audioTracks.count, 1)
        XCTAssertEqual(project.timeline.audioTracks[0].role, .voiceover)
        XCTAssertNotNil(project.assets[take1.asset.id])

        // Read written WAV back via AudioWaveformAnalyzer
        let reloaded = try AudioWaveformAnalyzer.loadMonoPCM(from: take1.fileURL)
        XCTAssertEqual(reloaded.sampleRate, sampleRate, accuracy: 1.0)
        XCTAssertEqual(reloaded.samples.count, count)

        // Second voiceover appends onto the same .voiceover track
        let take2 = try VoiceoverRecorderEngine.finalizeRecording(
            monoSamples: mono,
            sampleRate: sampleRate,
            timelineStart: MediaTime(seconds: 1.2),
            into: &project,
            projectDirectory: projectDir,
            clipName: "Take 2"
        )
        XCTAssertEqual(take2.trackID, take1.trackID)
        XCTAssertEqual(project.timeline.audioTracks.count, 1)
        XCTAssertEqual(project.timeline.audioTracks[0].clips.count, 2)
    }

    func testProjectPackageManagerCRUDPruneAndDAGAudit() throws {
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarProjectsRoot_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let manager = ProjectPackageManager()
        let created1 = try manager.createProject(name: "Edit One", in: rootDir)
        let created2 = try manager.createProject(name: "Edit Two", in: rootDir)

        var list = try manager.listProjects(in: rootDir)
        XCTAssertEqual(list.count, 2)
        XCTAssertTrue(list.contains { $0.id == created1.project.id })
        XCTAssertTrue(list.contains { $0.id == created2.project.id })

        // Duplicate project 1 with custom name
        let duplicated = try manager.duplicateProject(at: created1.directory, newName: "Edit One Remix", in: rootDir)
        XCTAssertNotEqual(duplicated.project.id, created1.project.id)
        XCTAssertEqual(duplicated.project.name, "Edit One Remix")

        // Rename project 2
        let renamed = try manager.renameProject(at: created2.directory, to: "Final Cut")
        XCTAssertEqual(renamed.name, "Final Cut")

        // Orphaned file pruning keeps registered media and removes unreferenced files
        var proj = created1.project
        let keptRel = "Media/kept.txt"
        try Data("keep".utf8).write(to: created1.directory.appendingPathComponent(keptRel))
        try Data("orphan1".utf8).write(to: created1.directory.appendingPathComponent("Media/orphan1.tmp"))
        try Data("orphan2".utf8).write(to: created1.directory.appendingPathComponent("Baked/stale_old.mov"))
        proj.registerAsset(MediaAsset(kind: .photo, relativePath: keptRel, originalFilename: "kept.txt"))

        let pruned = try manager.pruneUnusedMedia(in: proj, projectDirectory: created1.directory)
        XCTAssertEqual(pruned, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: created1.directory.appendingPathComponent(keptRel).path))

        // DAG recipe integrity auditing
        let validNode = RecipeNode(label: "ML", kind: .multiLayerComposite(composition: MultiLayerComposition()))
        let validRecipe = BakeRecipe(name: "Healthy", outputNodeID: validNode.id, nodes: [validNode.id: validNode])
        proj.registerRecipe(validRecipe)
        XCTAssertTrue(manager.auditProjectRecipes(proj).isEmpty)

        let brokenRecipe = BakeRecipe(name: "Broken", outputNodeID: RecipeNodeID(), nodes: [:])
        proj.registerRecipe(brokenRecipe)
        let issues = manager.auditProjectRecipes(proj)
        XCTAssertEqual(issues.count, 1)
        XCTAssertNotNil(issues[brokenRecipe.id])

        // Delete duplicated bundle
        try manager.deleteProject(at: duplicated.directory)
        list = try manager.listProjects(in: rootDir)
        XCTAssertEqual(list.count, 2)
    }

    @MainActor
    func testWorkspaceMaskingTrackingAndVoiceoverIntegration() throws {
        let stack = try OpenStarRenderStack()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarMaskWS_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = EditorWorkspaceStore(projectDirectory: tempDir, renderStack: stack)
        let baseLayerID = try XCTUnwrap(store.selectedLayerID)

        // Attach AI Rotoscope (with neon cyan outline) + Star Shape Mask
        let rotoMask = try store.attachAIRotoscopeToSelectedLayer(quality: .fast, neonOutlineColor: .neonCyan, outlineWidth: 0.02)
        let starMask = try store.attachShapeMaskToSelectedLayer(kind: .star(points: 5, innerRadiusRatio: 0.45), feather: 0.03)
        XCTAssertEqual(store.activeComposition.layers[0].masks.count, 2)
        XCTAssertEqual(store.activeComposition.layers[0].masks[0].id, rotoMask.id)
        XCTAssertEqual(store.activeComposition.layers[0].masks[1].id, starMask.id)

        // Track Matte & Planar Motion Track Baking
        let matteLayer = store.addLayer(name: "Matte", kind: .generator(.solidColor(.white)))
        store.selectedLayerID = baseLayerID
        try store.setTrackMatteForSelectedLayer(TrackMatteSpec(mode: .alpha, sourceLayerID: matteLayer.id))
        XCTAssertEqual(store.activeComposition.layers[0].trackMatte.mode, .alpha)

        let track = MotionTrackData(
            name: "Subject Follow",
            sourceLayerID: baseLayerID,
            samples: [
                MotionTrackSample(time: .zero, position: NormalizedPoint(x: 0.5, y: 0.5), scale: 1.0, rotationDegrees: 0.0),
                MotionTrackSample(time: MediaTime(seconds: 0.5), position: NormalizedPoint(x: 0.65, y: 0.4), scale: 1.2, rotationDegrees: 15.0)
            ],
            smoothing: 0.0
        )
        try store.bakeMotionTrackToSelectedLayer(track)
        XCTAssertEqual(store.activeComposition.layers[0].motionTrackBinding, track.id)
        XCTAssertEqual(store.activeComposition.layers[0].transform.positionX.keyframes.count, 2)

        // Attach Voiceover Take through Store
        let voSamples = [Float](repeating: 0.25, count: 4_410)
        let vo = try store.attachVoiceoverTake(monoSamples: voSamples, sampleRate: 44_100.0, clipName: "Intro VO")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vo.fileURL.path))
        XCTAssertEqual(store.project.timeline.audioTracks.first?.role, .voiceover)

        // Live GPU render of the masked + tracked MultiLayerComposition
        let targetTex = try stack.textureCache.makeRenderTarget(width: 128, height: 128, pixelFormat: .bgra8Unorm)
        let cmd = try XCTUnwrap(stack.deviceContext.commandQueue.makeCommandBuffer())
        try stack.renderCompositionFrame(
            composition: store.activeComposition,
            canvas: CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 128, height: 128)),
            at: MediaTime(seconds: 0.25),
            into: targetTex,
            commandBuffer: cmd
        )
        cmd.commit()
        cmd.waitUntilCompleted()
        XCTAssertNil(cmd.error)

        // Undo reverts voiceover cleanly
        XCTAssertTrue(store.undo())
        XCTAssertTrue(store.project.timeline.audioTracks.isEmpty)
    }
}
