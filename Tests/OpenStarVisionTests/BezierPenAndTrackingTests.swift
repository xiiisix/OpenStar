import XCTest
import OpenStarCore
@testable import OpenStarVision

final class BezierPenAndTrackingTests: XCTestCase {
    func testBezierPathMorphsWithMatchingAndDifferingVertexCountsAndContainmentWorks() {
        let triangle = BezierPenPathSnapshot(
            vertices: [
                BezierMaskVertex(position: NormalizedPoint(x: 0.5, y: 0.1)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.9, y: 0.9)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.1, y: 0.9))
            ],
            isClosed: true
        )
        let square = BezierPenPathSnapshot(
            vertices: [
                BezierMaskVertex(position: NormalizedPoint(x: 0.2, y: 0.2)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.8, y: 0.2)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.8, y: 0.8)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.2, y: 0.8))
            ],
            isClosed: true
        )

        XCTAssertTrue(BezierPenPathEngine.containsPoint(NormalizedPoint(x: 0.5, y: 0.5), in: square))
        XCTAssertFalse(BezierPenPathEngine.containsPoint(NormalizedPoint(x: 0.05, y: 0.05), in: square))

        let track = AnimatableProperty<BezierPenPathSnapshot>(
            baseValue: triangle,
            keyframes: [
                Keyframe(time: .zero, value: triangle, easingOut: .linear),
                Keyframe(time: MediaTime(seconds: 2.0), value: square, easingOut: .linear)
            ]
        )

        let mid = BezierPenPathEngine.interpolatePath(track, at: MediaTime(seconds: 1.0))
        XCTAssertEqual(mid.vertices.count, 4)
        XCTAssertTrue(BezierPenPathEngine.containsPoint(NormalizedPoint(x: 0.5, y: 0.55), in: mid))
    }

    func testBezierPenEditorSessionAddInsertMoveCurveAndCommit() {
        var session = BezierPenEditorSession()
        session.addVertex(at: NormalizedPoint(x: 0.2, y: 0.2))
        session.addVertex(at: NormalizedPoint(x: 0.8, y: 0.2))
        session.addVertex(at: NormalizedPoint(x: 0.8, y: 0.8))
        session.addVertex(at: NormalizedPoint(x: 0.2, y: 0.8))

        session.insertVertex(onSegment: 0, t: 0.5)
        XCTAssertEqual(session.snapshot.vertices.count, 5)
        XCTAssertEqual(session.snapshot.vertices[1].position.x, 0.5, accuracy: 1e-4)

        session.moveOutTangent(index: 1, to: Vector2D(x: 0.1, y: 0.05), mirrorOpposite: true)
        XCTAssertEqual(session.snapshot.vertices[1].inTangent.x, -0.1, accuracy: 1e-6)
        XCTAssertEqual(session.snapshot.vertices[1].inTangent.y, -0.05, accuracy: 1e-6)

        var cfg = BezierPenMaskConfig()
        session.commitKeyframe(into: &cfg, at: MediaTime(seconds: 1.5))
        XCTAssertEqual(cfg.path.keyframes.count, 1)
    }

    func testVisionCoordinateBridgeTwoPointUnwrappingSmoothingAndBaking() {
        let orig = NormalizedRect(x: 0.2, y: 0.15, width: 0.3, height: 0.4)
        let visionRect = VisionCoordinateBridge.toVisionRect(orig)
        XCTAssertEqual(Double(visionRect.origin.y), 0.45, accuracy: 1e-6)
        let roundTrip = VisionCoordinateBridge.fromVisionRect(visionRect)
        XCTAssertEqual(roundTrip.x, orig.x, accuracy: 1e-6)
        XCTAssertEqual(roundTrip.y, orig.y, accuracy: 1e-6)
        XCTAssertEqual(roundTrip.width, orig.width, accuracy: 1e-6)
        XCTAssertEqual(roundTrip.height, orig.height, accuracy: 1e-6)

        // Two-point planar solver unwraps smoothly past +180° -> +190° instead of jumping to -170°
        let refA = NormalizedPoint(x: 0.4, y: 0.5)
        let refB = NormalizedPoint(x: 0.6, y: 0.5)
        let angleRad = 190.0 * Double.pi / 180.0
        let cosA = cos(angleRad)
        let sinA = sin(angleRad)
        let curA = NormalizedPoint(x: 0.5 - 0.2 * cosA, y: 0.5 - 0.2 * sinA)
        let curB = NormalizedPoint(x: 0.5 + 0.2 * cosA, y: 0.5 + 0.2 * sinA)
        let solved = PlanarTrackMath.twoPointTransform(
            referenceA: refA,
            referenceB: refB,
            currentA: curA,
            currentB: curB,
            previousRotationDegrees: 175.0
        )
        XCTAssertEqual(solved.scale, 2.0, accuracy: 1e-3)
        XCTAssertEqual(solved.rotationDegrees, 190.0, accuracy: 0.5)

        // Bake track onto a Null Controller and verify keyframe conversion
        let samples = [
            MotionTrackSample(time: .zero, position: NormalizedPoint(x: 0.5, y: 0.5), scale: 1.0, rotationDegrees: 0.0),
            MotionTrackSample(time: MediaTime(seconds: 0.5), position: NormalizedPoint(x: 0.75, y: 0.25), scale: 1.5, rotationDegrees: 45.0),
            MotionTrackSample(time: MediaTime(seconds: 1.0), position: NormalizedPoint(x: 0.75, y: 0.25), scale: 1.5, rotationDegrees: 45.0)
        ]
        let trackData = MotionTrackData(sourceLayerID: LayerID(), samples: samples, smoothing: 0.0)
        var nullLayer = Layer(name: "Track Null", kind: .nullController)
        MotionTrackBaker.bakeTrack(trackData, onto: &nullLayer)

        XCTAssertEqual(nullLayer.motionTrackBinding, trackData.id)
        XCTAssertEqual(nullLayer.transform.positionX.keyframes[1].value, 0.5, accuracy: 1e-4)
        XCTAssertEqual(nullLayer.transform.positionY.keyframes[1].value, 0.5, accuracy: 1e-4)
        XCTAssertEqual(nullLayer.transform.scaleX.keyframes[1].value, 1.5, accuracy: 1e-4)
        XCTAssertEqual(nullLayer.transform.rotationZ.keyframes[1].value, 45.0, accuracy: 1e-4)
    }
}
