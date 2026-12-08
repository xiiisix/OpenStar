import XCTest
@testable import OpenStarCore

final class EffectCatalogAndGraphTests: XCTestCase {
    func testAll50EffectsRegisteredWithValidParameters() throws {
        let descriptors = EffectCatalog.allDescriptors
        XCTAssertEqual(descriptors.count, 50)
        XCTAssertEqual(EffectIdentifier.allCases.count, 50)

        let numbers = descriptors.map(\.number)
        XCTAssertEqual(numbers, Array(1...50))

        let uniqueIDs = Set(descriptors.map(\.identifier))
        XCTAssertEqual(uniqueIDs.count, 50)
        XCTAssertEqual(uniqueIDs, Set(EffectIdentifier.allCases))

        for descriptor in descriptors {
            XCTAssertFalse(descriptor.displayName.isEmpty)
            XCTAssertFalse(descriptor.shaderFunctionName.isEmpty)
            XCTAssertFalse(descriptor.parameters.isEmpty)

            for param in descriptor.parameters {
                XCTAssertTrue(
                    param.type.accepts(param.defaultValue),
                    "Default value for \(descriptor.identifier.rawValue).\(param.id) failed type acceptance."
                )
            }

            let instance = EffectCatalog.makeInstance(of: descriptor.identifier)
            try instance.validate(against: descriptor)
        }
    }

    func testOutOfRangeEffectParameterRejected() {
        let descriptor = EffectCatalog.descriptor(for: .motionTile)
        var instance = EffectCatalog.makeInstance(of: .motionTile)
        instance.parameters["tileWidth"] = AnimatableProperty(baseValue: .float(999.0))

        XCTAssertThrowsError(try instance.validate(against: descriptor)) { error in
            guard case .invalidEffectParameter(let effectID, let paramID, _) = error as? OpenStarError else {
                return XCTFail("Expected invalidEffectParameter, got \(error)")
            }
            XCTAssertEqual(effectID, .motionTile)
            XCTAssertEqual(paramID, "tileWidth")
        }
    }

    func testCubicBezierOvershootInvertMirrorAndBuiltInLibrary() {
        let overshoot = CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: -0.35)
        XCTAssertEqual(overshoot.y1, 1.45, accuracy: 0.0001)
        XCTAssertEqual(overshoot.y2, -0.35, accuracy: 0.0001)

        // Clamping beyond [-0.5, 1.5]
        let clamped = CubicBezierCurve(x1: -1.0, y1: -2.0, x2: 2.0, y2: 3.0)
        XCTAssertEqual(clamped.x1, 0.0)
        XCTAssertEqual(clamped.y1, CubicBezierCurve.minY)
        XCTAssertEqual(clamped.x2, 1.0)
        XCTAssertEqual(clamped.y2, CubicBezierCurve.maxY)

        // Invert flips Y around 0.5; double invert is identity
        let doubleInverted = overshoot.inverted().inverted()
        XCTAssertEqual(doubleInverted.x1, overshoot.x1, accuracy: 0.0001)
        XCTAssertEqual(doubleInverted.y1, overshoot.y1, accuracy: 0.0001)
        XCTAssertEqual(doubleInverted.x2, overshoot.x2, accuracy: 0.0001)
        XCTAssertEqual(doubleInverted.y2, overshoot.y2, accuracy: 0.0001)

        // Mirror swaps P1 <-> P2 reflected across (0.5, 0.5); double mirror is identity
        let mirroredEaseIn = CubicBezierCurve.easeIn.mirrored()
        XCTAssertEqual(mirroredEaseIn.x1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(mirroredEaseIn.y1, 0.0, accuracy: 0.0001)
        XCTAssertEqual(mirroredEaseIn.x2, 0.58, accuracy: 0.0001)
        XCTAssertEqual(mirroredEaseIn.y2, 1.0, accuracy: 0.0001)
        XCTAssertEqual(overshoot.mirrored().mirrored().y1, overshoot.y1, accuracy: 0.0001)

        // Verify all 19 built-in Graph Library presets exist
        XCTAssertEqual(GraphPresetLibrary.builtInPresets.count, 19)
        XCTAssertNotNil(GraphPresetLibrary.preset(named: "Whip-Pan"))
        XCTAssertNotNil(GraphPresetLibrary.preset(named: "Back / Overshoot Out"))
        XCTAssertNotNil(GraphPresetLibrary.preset(named: "Step / Hold"))

        // Clipboard operations
        var prop = AnimatableProperty<Double>(
            baseValue: 0.0,
            keyframes: [
                Keyframe(time: .zero, value: 0.0, easingOut: .cubicBezier(.easeIn)),
                Keyframe(time: MediaTime(seconds: 1.0), value: 100.0, easingOut: .linear),
                Keyframe(time: MediaTime(seconds: 2.0), value: 200.0, easingOut: .linear)
            ]
        )
        let copied = GraphClipboardOps.copyGraph(from: prop, keyframeIndex: 0)
        XCTAssertEqual(copied, .cubicBezier(.easeIn))

        GraphClipboardOps.applyGraphToAll(.cubicBezier(overshoot), in: &prop)
        XCTAssertTrue(prop.keyframes.allSatisfy { $0.easingOut == .cubicBezier(overshoot) })

        GraphClipboardOps.mirrorGraph(in: &prop, keyframeIndex: 1)
        XCTAssertEqual(prop.keyframes[1].easingOut, .cubicBezier(overshoot.mirrored()))
    }
}
