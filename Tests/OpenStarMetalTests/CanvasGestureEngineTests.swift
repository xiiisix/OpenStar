import XCTest
import OpenStarCore
@testable import OpenStarMetal

final class CanvasGestureEngineTests: XCTestCase {
    func testSimultaneousPanPinchRotateAndLinkedScale() {
        var engine = CanvasGestureEngine()
        engine.beginGesture(initial: GestureTransformState(scaleLinked: true))

        let update = engine.updateSimultaneousGesture(
            translationNormalized: Vector2D(x: 0.3, y: -0.4),
            scaleFactor: 1.5,
            rotationDeltaDegrees: 42.0
        )

        XCTAssertEqual(update.transform.positionX, 0.3, accuracy: 1e-6)
        XCTAssertEqual(update.transform.positionY, -0.4, accuracy: 1e-6)
        XCTAssertEqual(update.transform.scaleX, 1.5, accuracy: 1e-6)
        XCTAssertEqual(update.transform.scaleY, 1.5, accuracy: 1e-6)
        XCTAssertEqual(update.transform.rotationZDegrees, 42.0, accuracy: 1e-6)
        XCTAssertTrue(update.activeGuides.isEmpty)
    }

    func testMagneticSnapDetentsFireOnceOnEnterAndEscapeSmoothly() {
        var engine = CanvasGestureEngine()
        engine.beginGesture(initial: GestureTransformState(positionX: 0.1, positionY: 0.1, rotationZDegrees: 85.0))

        // Enter 90 deg angle lock (85 + 3 = 88 -> within 3.5 deg threshold of 90)
        let u1 = engine.updateSimultaneousGesture(
            translationNormalized: .zero,
            scaleFactor: 1.0,
            rotationDeltaDegrees: 3.0
        )
        XCTAssertEqual(u1.transform.rotationZDegrees, 90.0, accuracy: 1e-6)
        XCTAssertEqual(u1.activeGuides, [.angleLock(90.0)])
        XCTAssertEqual(u1.newDetentEvents, [.enteredGuide(.angleLock(90.0))])

        // Stay inside 90 deg snap zone -> still snapped, NO duplicate haptic detent event
        let u2 = engine.updateSimultaneousGesture(
            translationNormalized: .zero,
            scaleFactor: 1.0,
            rotationDeltaDegrees: 1.0
        )
        XCTAssertEqual(u2.transform.rotationZDegrees, 90.0, accuracy: 1e-6)
        XCTAssertTrue(u2.newDetentEvents.isEmpty)

        // Break free beyond 93.5 deg (raw accumulator was 89, +5 -> 94 deg)
        let u3 = engine.updateSimultaneousGesture(
            translationNormalized: .zero,
            scaleFactor: 1.0,
            rotationDeltaDegrees: 5.0
        )
        XCTAssertEqual(u3.transform.rotationZDegrees, 94.0, accuracy: 1e-6)
        XCTAssertTrue(u3.activeGuides.isEmpty)

        // Snap to vertical & horizontal center lines
        let u4 = engine.updateSimultaneousGesture(
            translationNormalized: Vector2D(x: -0.09, y: -0.09),
            scaleFactor: 1.0,
            rotationDeltaDegrees: 0.0
        )
        XCTAssertEqual(u4.transform.positionX, 0.0, accuracy: 1e-6)
        XCTAssertEqual(u4.transform.positionY, 0.0, accuracy: 1e-6)
        XCTAssertTrue(u4.activeGuides.contains(.verticalCenter))
        XCTAssertTrue(u4.activeGuides.contains(.horizontalCenter))
    }

    func testAnchorDragModeAndRotationClamping() {
        var engine = CanvasGestureEngine()
        engine.beginGesture(initial: GestureTransformState(rotationZDegrees: 3590.0))

        let clampedRot = engine.updateSimultaneousGesture(
            translationNormalized: .zero,
            scaleFactor: 1.0,
            rotationDeltaDegrees: 50.0
        )
        XCTAssertEqual(clampedRot.transform.rotationZDegrees, 3600.0)

        let anchorUpdate = engine.updateSimultaneousGesture(
            translationNormalized: Vector2D(x: -0.4, y: 0.4),
            scaleFactor: 1.0,
            rotationDeltaDegrees: 0.0,
            isAnchorDragMode: true
        )
        XCTAssertEqual(anchorUpdate.transform.anchorPoint.x, 0.3, accuracy: 1e-6)
        XCTAssertEqual(anchorUpdate.transform.anchorPoint.y, 0.3, accuracy: 1e-6)
    }
}
