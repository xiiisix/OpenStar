import XCTest
import simd
import OpenStarCore
@testable import OpenStarMetal

final class TransformMath3DTests: XCTestCase {
    func testPerspectiveCameraMapsZZeroCornersToNDCForAllFOVs() {
        let aspect: Float = 9.0 / 16.0
        for fov in [15.0, 55.0, 90.0, 120.0] {
            let camera = PerspectiveCamera(fovDegrees: fov)
            let vp = camera.viewProjectionMatrix(aspectRatio: aspect)

            let topRightWorld = SIMD4<Float>(aspect, 1.0, 0.0, 1.0)
            let clip = simd_mul(vp, topRightWorld)
            let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w

            XCTAssertEqual(ndc.x, 1.0, accuracy: 1e-4, "Failed X mapping at FOV \(fov)")
            XCTAssertEqual(ndc.y, 1.0, accuracy: 1e-4, "Failed Y mapping at FOV \(fov)")
            XCTAssertGreaterThan(ndc.z, 0.0)
            XCTAssertLessThan(ndc.z, 1.0)
        }
    }

    func testMovableAnchorPointPivotRotation() {
        let viewportAspect: Float = 1.0
        let layerAspect: Float = 1.0

        // Rotate 90 degrees CCW around top-left corner anchor (0.0, 0.0)
        let evalTopLeftAnchor = EvaluatedTransform3D(
            position: .zero,
            scale: SIMD2<Float>(1, 1),
            rotationDegrees: SIMD3<Float>(0, 0, 90),
            anchorPoint: SIMD2<Float>(0.0, 0.0)
        )
        let mat = TransformMath3D.localMatrix(
            from: evalTopLeftAnchor,
            layerAspect: layerAspect,
            viewportAspect: viewportAspect
        )

        // Top-left corner (-1, +1) must remain fixed at (-1, +1)
        let topLeftCorner = simd_mul(mat, SIMD4<Float>(-1, 1, 0, 1))
        XCTAssertEqual(topLeftCorner.x, -1.0, accuracy: 1e-4)
        XCTAssertEqual(topLeftCorner.y, 1.0, accuracy: 1e-4)

        // Bottom-left corner (-1, -1) swings 90 deg CCW around (-1, +1) -> (+1, +1)
        let bottomLeftCorner = simd_mul(mat, SIMD4<Float>(-1, -1, 0, 1))
        XCTAssertEqual(bottomLeftCorner.x, 1.0, accuracy: 1e-4)
        XCTAssertEqual(bottomLeftCorner.y, 1.0, accuracy: 1e-4)
    }

    func testParentNullHierarchyAndOpacityInheritance() {
        let nullID = LayerID()
        let childID = LayerID()

        let nullLayer = Layer(
            id: nullID,
            name: "Null Rig",
            zIndex: 0,
            kind: .nullController,
            transform: Transform3D(
                positionX: AnimatableProperty(baseValue: 0.5),
                scaleX: AnimatableProperty(baseValue: 2.0),
                scaleY: AnimatableProperty(baseValue: 2.0),
                rotationZ: AnimatableProperty(baseValue: 1800.0) // 5 full rotations
            ),
            opacity: AnimatableProperty(baseValue: 0.5)
        )

        let childLayer = Layer(
            id: childID,
            name: "Child",
            zIndex: 1,
            kind: .liveCamera,
            parentLayerID: nullID,
            transform: Transform3D(
                positionX: AnimatableProperty(baseValue: 0.25)
            ),
            opacity: AnimatableProperty(baseValue: 0.5)
        )

        let comp = MultiLayerComposition(layers: [nullLayer, childLayer])
        let result = TransformMath3D.worldTransform(
            for: childID,
            in: comp,
            at: .zero,
            layerAspectByID: [nullID: 1.0, childID: 1.0],
            viewportAspect: 1.0,
            gyroSample: nil
        )

        XCTAssertEqual(result.effectiveOpacity, 0.25, accuracy: 1e-5)

        // Parent has 1800 deg (5*360 = 0 mod 360), scale 2.0, posX 0.5; child local origin maps to 0.5 + 2.0 * 0.25 = 1.0
        let worldOrigin = simd_mul(result.worldMatrix, SIMD4<Float>(0, 0, 0, 1))
        XCTAssertEqual(worldOrigin.x, 1.0, accuracy: 1e-4)
        XCTAssertEqual(worldOrigin.y, 0.0, accuracy: 1e-4)
    }

    func testGyroParallaxSolverApplyAndSmooth() {
        var evaluated = EvaluatedTransform3D()
        let link = GyroParallaxLink(
            isEnabled: true,
            xSensitivity: 0.5,
            ySensitivity: 0.25,
            tiltPitchSensitivity: 1.0,
            tiltYawSensitivity: 1.0,
            smoothing: 0.5,
            invertAxes: false
        )
        let sample = GyroParallaxSample(pitchRadians: 0.2, rollRadians: 0.4, yawRadians: -0.1)
        GyroParallaxSolver.apply(to: &evaluated, link: link, sample: sample)

        XCTAssertEqual(evaluated.position.x, 0.2, accuracy: 1e-4)
        XCTAssertEqual(evaluated.position.y, 0.05, accuracy: 1e-4)
        XCTAssertGreaterThan(evaluated.rotationDegrees.x, 10.0)
        XCTAssertLessThan(evaluated.rotationDegrees.y, -5.0)

        let smoothed = GyroParallaxSolver.smooth(previous: .zero, current: sample, smoothing: 0.5)
        XCTAssertEqual(smoothed.rollRadians, 0.2, accuracy: 1e-6)
    }
}
