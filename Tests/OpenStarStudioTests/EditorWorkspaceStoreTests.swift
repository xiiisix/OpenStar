import Foundation
import XCTest
import OpenStarAudio
import OpenStarCore
import OpenStarMetal
import OpenStarMotion
import OpenStarQR
import OpenStarStudio

@MainActor
final class EditorWorkspaceStoreTests: XCTestCase {

    func testWorkspaceMultiLayerEffectsGesturesAndUndoRedo() throws {
        let stack = try OpenStarRenderStack()
        let store = EditorWorkspaceStore(renderStack: stack)

        XCTAssertEqual(store.activeComposition.layers.count, 1)
        XCTAssertFalse(store.canUndo)

        // Search and apply from the 2,738-effect MegaEffectLibrary
        let glowMatches = store.searchEffects(query: "glow", limit: 10)
        XCTAssertFalse(glowMatches.isEmpty)
        let applied = try store.applyLibraryEffect(id: glowMatches[0].id)
        XCTAssertFalse(applied.isEmpty)
        XCTAssertEqual(store.activeComposition.layers[0].effects.count, applied.count)
        XCTAssertTrue(store.canUndo)

        // Add a 3D Text layer and modify blend mode / visibility
        let textLayer = store.addLayer(
            name: "Hero Text",
            kind: .text3D(TypographySpec(text: "STAR")),
            blendMode: .screen
        )
        XCTAssertEqual(store.activeComposition.layers.count, 2)
        XCTAssertEqual(store.selectedLayerID, textLayer.id)

        store.setBlendMode(.overlay, for: textLayer.id)
        XCTAssertEqual(store.activeComposition.layers[1].blendMode, .overlay)

        store.toggleLayerVisibility(textLayer.id)
        XCTAssertFalse(store.activeComposition.layers[1].isVisible)

        // Simultaneous direct canvas gesture snapping near center (0, 0)
        store.gestureEngine.beginGesture(initial: GestureTransformState(positionX: 0.1, positionY: 0.1))
        let update = store.applyCanvasGesture(
            translationNormalized: Vector2D(x: -0.09, y: -0.09),
            scaleFactor: 1.25,
            rotationDeltaDegrees: 89.0
        )
        XCTAssertNotNil(update)
        XCTAssertEqual(update?.transform.positionX ?? 1.0, 0.0, accuracy: 1e-6)
        XCTAssertEqual(update?.transform.positionY ?? 1.0, 0.0, accuracy: 1e-6)
        XCTAssertEqual(update?.transform.rotationZDegrees ?? 0.0, 90.0, accuracy: 1e-6)
        XCTAssertFalse(store.activeSnapGuides.isEmpty)

        // Undo / Redo round-trip
        XCTAssertTrue(store.undo()) // undo toggleLayerVisibility
        XCTAssertTrue(store.activeComposition.layers[1].isVisible)
        XCTAssertTrue(store.undo()) // undo setBlendMode
        XCTAssertEqual(store.activeComposition.layers[1].blendMode, .screen)
        XCTAssertTrue(store.undo()) // undo addLayer
        XCTAssertEqual(store.activeComposition.layers.count, 1)
        XCTAssertTrue(store.canRedo)

        XCTAssertTrue(store.redo()) // redo addLayer
        XCTAssertEqual(store.activeComposition.layers.count, 2)
    }

    func testWorkspaceBeatDetectionGraphAndQRRoundTrip() throws {
        let stack = try OpenStarRenderStack()
        let store = EditorWorkspaceStore(renderStack: stack)

        // Synthesize 2.5 seconds of 120 BPM drum clicks (beats every 0.5s)
        let sampleRate = 44_100.0
        let count = Int(sampleRate * 2.5)
        var samples = [Float](repeating: 0.0, count: count)
        for beatIdx in 0..<5 {
            let start = Int(Double(beatIdx) * 0.5 * sampleRate)
            for k in 0..<900 where (start + k) < count {
                let env = Float(exp(-Double(k) / 180.0))
                let tone = Float(sin(2.0 * Double.pi * 110.0 * Double(k) / sampleRate))
                samples[start + k] += env * tone * 0.95
            }
        }

        let detection = try store.autoDetectBeats(from: samples, sampleRate: sampleRate)
        XCTAssertGreaterThanOrEqual(detection.markers.count, 3)
        XCTAssertNotNil(store.masterFFTTrack)

        // Manual beat tap + frame step
        store.stepFrame(delta: 15)
        XCTAssertGreaterThan(store.playheadTime.seconds, 0.0)
        let countBeforeTap = store.project.timeline.beatMarkers.count
        store.tapBeatMarker(label: "Drop")
        XCTAssertEqual(store.project.timeline.beatMarkers.count, countBeforeTap + 1)

        // Bezier Graph Editor session controls
        let preset = try XCTUnwrap(GraphPresetLibrary.builtInPresets.first { $0.name == "Ease In" })
        store.applyGraphPreset(preset)
        let initialEasing = store.graphSession.easing
        store.invertActiveGraph()
        XCTAssertNotEqual(store.graphSession.easing, initialEasing)
        store.mirrorActiveGraph()

        // Apply an effect, export as OSQR1 QR Card, and re-import via importQRPreset
        let fxMatches = store.searchEffects(query: "shake", limit: 5)
        XCTAssertFalse(fxMatches.isEmpty)
        _ = try store.applyLibraryEffect(id: fxMatches[0].id)
        let fxCountBeforeQR = store.activeComposition.layers[0].effects.count

        let qrCard = try store.exportSelectedLayerAsQRCard(name: "Shake Preset")
        XCTAssertTrue(qrCard.encodeResult.qrString.hasPrefix(OpenStarQRConstants.prefix))
        XCTAssertGreaterThan(qrCard.pngData.count, 512)

        let imported = try store.importQRPreset(from: qrCard.encodeResult.qrString)
        XCTAssertEqual(imported.name, "Shake Preset")
        XCTAssertEqual(store.activeComposition.layers[0].effects.count, fxCountBeforeQR * 2)
    }

    func testWorkspaceAtomicSaveLoadAndBake() async throws {
        let stack = try OpenStarRenderStack()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarWorkspaceTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let project = OpenStarProject(
            name: "Studio Workspace Save",
            canvas: CanvasSettings(
                aspectRatio: .square1x1,
                resolution: PixelSize(width: 160, height: 160),
                frameRate: .fps30
            )
        )
        let store = EditorWorkspaceStore(
            project: project,
            projectDirectory: tempDir,
            renderStack: stack
        )
        store.activeComposition.duration = MediaTime(seconds: 0.3)
        store.tapBeatMarker(label: "Intro")

        let savedURL = try store.saveProject()
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedURL.path))

        let reloadedStore = EditorWorkspaceStore(renderStack: stack)
        try reloadedStore.loadProject(from: savedURL)
        XCTAssertEqual(reloadedStore.project.name, "Studio Workspace Save")
        XCTAssertEqual(reloadedStore.project.timeline.beatMarkers.count, 1)

        // Bake active composition onto the timeline
        let bakeResult = try await store.bakeActiveComposition()
        XCTAssertEqual(store.bakeProgress, 1.0, accuracy: 1e-6)
        XCTAssertFalse(store.isBaking)
        XCTAssertEqual(store.project.timeline.clips.count, 1)
        XCTAssertEqual(store.selectedClipID, bakeResult.clip.id)
        XCTAssertGreaterThan(bakeResult.exportReport.fileSizeBytes, 512)
    }
}
