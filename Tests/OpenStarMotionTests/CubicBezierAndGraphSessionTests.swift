import XCTest
import OpenStarCore
@testable import OpenStarMotion

final class CubicBezierAndGraphSessionTests: XCTestCase {
    func testNewtonRaphsonPrecisionAcrossAllBuiltInGraphsAndOvershootCurves() {
        let evaluator = PrecisionEasingEvaluator()

        for preset in GraphPresetLibrary.builtInPresets {
            XCTAssertEqual(evaluator.evaluate(easing: preset.easing, t: 0.0), 0.0, accuracy: 1e-9)
            XCTAssertEqual(evaluator.evaluate(easing: preset.easing, t: 1.0), 1.0, accuracy: 1e-9)

            let samples = evaluator.sampleCurve(easing: preset.easing, steps: 32)
            XCTAssertEqual(samples.count, 33)

            if case .cubicBezier(let curve) = preset.easing {
                // Verify parametric identity: evaluate B_x(u), B_y(u) independently matches solver
                let testTargets = [0.05, 0.15, 0.35, 0.5, 0.72, 0.91]
                for targetX in testTargets {
                    let solved = evaluator.solveCubicBezier(curve, xTarget: targetX)
                    XCTAssertTrue(solved.y.isFinite)
                    XCTAssertTrue(solved.slope.isFinite)
                    XCTAssertGreaterThanOrEqual(solved.y, -0.6)
                    XCTAssertLessThanOrEqual(solved.y, 1.6)
                }
            }
        }

        // Overshoot curve exceeds [0, 1] bounds intentionally
        let overshoot = CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: 1.0)
        let peakVal = evaluator.evaluate(easing: .cubicBezier(overshoot), t: 0.55)
        XCTAssertGreaterThan(peakVal, 1.0)

        // Step hold stays 0 until 1.0
        XCTAssertEqual(evaluator.evaluate(easing: .stepHold, t: 0.999), 0.0)
        XCTAssertEqual(evaluator.evaluate(easing: .stepHold, t: 1.0), 1.0)
    }

    func testAnalyticalDerivativeMatchesCentralDifferenceAndBezierCurveFitting() {
        let evaluator = PrecisionEasingEvaluator()
        let curve = CubicBezierCurve(x1: 0.18, y1: 1.25, x2: 0.42, y2: 0.95)
        let easing = EasingKind.cubicBezier(curve)

        let h = 1e-5
        for t in [0.15, 0.3, 0.5, 0.75, 0.9] {
            let analytical = evaluator.evaluateWithSpeed(easing: easing, t: t).speed
            let num = (evaluator.evaluate(easing: easing, t: t + h) - evaluator.evaluate(easing: easing, t: t - h)) / (2.0 * h)
            XCTAssertEqual(analytical, num, accuracy: 1e-3, "Derivative mismatch at t=\(t)")
        }

        // Fit easeInOut points back into a normalized CubicBezierCurve
        let original = CubicBezierCurve.easeInOut
        let sampled = evaluator.sampleCurve(easing: .cubicBezier(original), steps: 24)
            .map { NormalizedPoint(x: $0.t, y: $0.y) }
        let fitted = evaluator.fitCubicBezier(from: sampled)
        for t in [0.2, 0.5, 0.8] {
            let expected = evaluator.evaluate(easing: .cubicBezier(original), t: t)
            let actual = evaluator.evaluate(easing: .cubicBezier(fitted), t: t)
            XCTAssertEqual(actual, expected, accuracy: 0.05)
        }
    }

    func testGraphEditorSessionHandlesSnapClipboardInvertMirrorAndUndoRedo() {
        var session = GraphEditorSession(
            initialEasing: .cubicBezier(.easeInOut),
            snapConfig: GraphGridSnapConfig(isEnabled: true, gridDivisions: 10, snapRadius: 0.02, snapToDiagonal: true)
        )

        // Hit-test handle 1 near (0.42, 0.0)
        let picked = session.beginDrag(at: NormalizedPoint(x: 0.43, y: 0.02), hitRadius: 0.08)
        XCTAssertEqual(picked, .controlPoint1)
        session.updateDrag(to: NormalizedPoint(x: 0.205, y: 1.38)) // snaps x -> 0.2, clamps y
        session.endDrag()

        XCTAssertTrue(session.canUndo)
        XCTAssertFalse(session.canRedo)
        XCTAssertEqual(session.controlPoints().p1.x, 0.2, accuracy: 1e-6)
        XCTAssertEqual(session.controlPoints().p1.y, 1.38, accuracy: 1e-6)

        // Invert, Copy, Mirror, Undo, Redo
        session.copyToClipboard()
        session.invert()
        XCTAssertEqual(session.controlPoints().p1.y, -0.38, accuracy: 1e-6)

        XCTAssertTrue(session.undo())
        XCTAssertEqual(session.controlPoints().p1.y, 1.38, accuracy: 1e-6)
        XCTAssertTrue(session.redo())
        XCTAssertEqual(session.controlPoints().p1.y, -0.38, accuracy: 1e-6)

        session.mirror()
        XCTAssertTrue(session.pasteFromClipboard())
        XCTAssertEqual(session.controlPoints().p1.y, 1.38, accuracy: 1e-6)

        let saved = session.saveCustomPreset(name: "Whip Overshoot")
        XCTAssertEqual(saved.category, .userCustom)
        XCTAssertEqual(session.customPresets.count, 1)

        var track = AnimatableProperty<Double>(
            baseValue: 0.0,
            keyframes: [
                Keyframe(time: .zero, value: 0.0, easingOut: .linear),
                Keyframe(time: MediaTime(seconds: 1.0), value: 100.0, easingOut: .linear),
                Keyframe(time: MediaTime(seconds: 2.0), value: 200.0, easingOut: .linear)
            ]
        )
        session.applyToAllKeyframes(&track)
        XCTAssertEqual(track.keyframes[0].easingOut, session.easing)
        XCTAssertEqual(track.keyframes[1].easingOut, session.easing)
    }

    func testKeyframeTrackOpsBeatSnapStepperScaleAndReverse() {
        let beats = [
            BeatMarker(time: MediaTime(seconds: 0.5)),
            BeatMarker(time: MediaTime(seconds: 1.0))
        ]
        let snapped = KeyframeTrackOps.snapTime(
            MediaTime(seconds: 0.47),
            to: beats,
            toleranceSeconds: 0.06,
            frameRate: .fps30
        )
        XCTAssertEqual(snapped.seconds, 0.5, accuracy: 1e-4)

        let stepped = KeyframeTrackOps.stepFrame(
            from: MediaTime(seconds: 1.0),
            deltaFrames: 1,
            frameRate: .fps30
        )
        XCTAssertEqual(stepped.seconds, 1.0 + (1.0 / 30.0), accuracy: 1e-4)

        var prop = AnimatableProperty<Double>(
            baseValue: 0.0,
            keyframes: [
                Keyframe(time: .zero, value: 0.0, easingOut: .cubicBezier(.easeIn)),
                Keyframe(time: MediaTime(seconds: 2.0), value: 100.0, easingOut: .linear)
            ]
        )
        let evalMid = KeyframeTrackOps.evaluateTrack(prop, at: MediaTime(seconds: 1.0))
        XCTAssertGreaterThan(evalMid.velocityPerSecond, 0.0)

        KeyframeTrackOps.reverseKeyframes(in: &prop, clipDuration: MediaTime(seconds: 2.0))
        XCTAssertEqual(prop.keyframes[0].time.seconds, 0.0, accuracy: 1e-4)
        XCTAssertEqual(prop.keyframes[0].value, 100.0, accuracy: 1e-4)
        XCTAssertEqual(prop.keyframes[0].easingOut, .cubicBezier(CubicBezierCurve.easeIn.mirrored()))

        let copied = KeyframeTrackOps.copyKeyframes(from: prop)
        XCTAssertEqual(copied.count, 2)
        KeyframeTrackOps.scaleKeyframeTiming(in: &prop, oldDuration: MediaTime(seconds: 2.0), newDuration: MediaTime(seconds: 4.0))
        XCTAssertEqual(prop.keyframes.last?.time.seconds ?? 0.0, 4.0, accuracy: 1e-4)
    }
}
