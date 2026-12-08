import XCTest
import simd
import OpenStarCore
import OpenStarMetal
@testable import OpenStarShaders

final class ShaderMathAndUniformTests: XCTestCase {
    func testAllPart1UniformStructStridesMatchMetal16ByteAlignment() {
        XCTAssertEqual(MemoryLayout<MotionTileUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<CameraShakeUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<TwitchJitterUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<MotionZoomBlurUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<SpinSwirlUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<Cube3DUniforms>.stride, 96)
        XCTAssertEqual(MemoryLayout<FlipPageCurl3DUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<SplitScreenGridUniforms>.stride, 64)
        XCTAssertEqual(MemoryLayout<EchoGhostTrailUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<SlitScanUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<WaveWarpUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<RippleUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<TurbulentDisplaceUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<PinchBulgeTwirlUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<FisheyeLensUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<CornerPinUniforms>.stride, 96)
        XCTAssertEqual(MemoryLayout<LiquifyMeshUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<MirrorKaleidoscopeUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<SpherizeCylinderUniforms>.stride, 32)
    }

    func testPerspectiveHomographyMapsCornersExactly() {
        let identity = PerspectiveHomography.computeDestinationToSource(
            topLeft: SIMD2<Float>(0, 0),
            topRight: SIMD2<Float>(1, 0),
            bottomLeft: SIMD2<Float>(0, 1),
            bottomRight: SIMD2<Float>(1, 1)
        )
        let idCenter = PerspectiveHomography.project(identity, point: SIMD2<Float>(0.5, 0.5))
        XCTAssertNotNil(idCenter)
        XCTAssertEqual(idCenter?.x ?? -1, 0.5, accuracy: 1e-4)
        XCTAssertEqual(idCenter?.y ?? -1, 0.5, accuracy: 1e-4)

        // Arbitrary perspective trapezoid
        let tl = SIMD2<Float>(0.18, 0.12)
        let tr = SIMD2<Float>(0.88, 0.20)
        let bl = SIMD2<Float>(0.08, 0.92)
        let br = SIMD2<Float>(0.94, 0.84)
        let h = PerspectiveHomography.computeDestinationToSource(
            topLeft: tl,
            topRight: tr,
            bottomLeft: bl,
            bottomRight: br
        )

        let pTL = PerspectiveHomography.project(h, point: tl)!
        let pTR = PerspectiveHomography.project(h, point: tr)!
        let pBL = PerspectiveHomography.project(h, point: bl)!
        let pBR = PerspectiveHomography.project(h, point: br)!

        XCTAssertEqual(pTL.x, 0.0, accuracy: 1e-4)
        XCTAssertEqual(pTL.y, 0.0, accuracy: 1e-4)
        XCTAssertEqual(pTR.x, 1.0, accuracy: 1e-4)
        XCTAssertEqual(pTR.y, 0.0, accuracy: 1e-4)
        XCTAssertEqual(pBL.x, 0.0, accuracy: 1e-4)
        XCTAssertEqual(pBL.y, 1.0, accuracy: 1e-4)
        XCTAssertEqual(pBR.x, 1.0, accuracy: 1e-4)
        XCTAssertEqual(pBR.y, 1.0, accuracy: 1e-4)
    }

    func testLiquifyMeshSmudgeAndRestoreStrokes() {
        var mesh = LiquifyMeshDisplacement(columns: 17, rows: 17)
        LiquifyMeshController.applySmudgeStroke(
            on: &mesh,
            from: NormalizedPoint(x: 0.5, y: 0.5),
            to: NormalizedPoint(x: 0.6, y: 0.5),
            radius: 0.25,
            strength: 1.0
        )

        let centerIndex = 8 * 17 + 8
        XCTAssertEqual(mesh.deltas[centerIndex].x, 0.1, accuracy: 1e-5)
        XCTAssertEqual(mesh.deltas[centerIndex].y, 0.0, accuracy: 1e-5)
        // Far corner (0,0) outside radius remains zero
        XCTAssertEqual(mesh.deltas[0].x, 0.0, accuracy: 1e-6)

        LiquifyMeshController.applyRestoreStroke(
            on: &mesh,
            at: NormalizedPoint(x: 0.5, y: 0.5),
            radius: 0.25,
            strength: 1.0
        )
        XCTAssertEqual(mesh.deltas[centerIndex].x, 0.0, accuracy: 1e-6)
    }

    func testEffectParameterEvaluatorInterpolatesAnimatedKeyframes() {
        let eval = EffectParameterEvaluator()
        var fx = EffectCatalog.makeInstance(of: .motionTile)
        fx.parameters["tileWidth"] = AnimatableProperty(
            baseValue: .float(1.0),
            keyframes: [
                Keyframe(time: .zero, value: .float(1.0), easingOut: .linear),
                Keyframe(time: MediaTime(seconds: 2.0), value: .float(3.0), easingOut: .linear)
            ]
        )

        let midWidth = eval.float("tileWidth", in: fx, at: MediaTime(seconds: 1.0))
        XCTAssertEqual(midWidth, 2.0, accuracy: 1e-4)
        // Unanimated parameter falls back cleanly
        XCTAssertEqual(eval.bool("mirrorEdges", in: fx, at: .zero), true)
    }
}
