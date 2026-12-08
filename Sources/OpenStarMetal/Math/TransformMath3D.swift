import Foundation
import simd
import OpenStarCore

public struct EvaluatedTransform3D: Sendable, Equatable {
    public var position: SIMD3<Float>
    public var scale: SIMD2<Float>
    public var rotationDegrees: SIMD3<Float>
    public var skewDegrees: SIMD2<Float>
    public var anchorPoint: SIMD2<Float>
    public var opacity: Float

    public init(
        position: SIMD3<Float> = .zero,
        scale: SIMD2<Float> = SIMD2<Float>(1.0, 1.0),
        rotationDegrees: SIMD3<Float> = .zero,
        skewDegrees: SIMD2<Float> = .zero,
        anchorPoint: SIMD2<Float> = SIMD2<Float>(0.5, 0.5),
        opacity: Float = 1.0
    ) {
        self.position = position
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.skewDegrees = skewDegrees
        self.anchorPoint = anchorPoint
        self.opacity = opacity
    }
}

/// 3D perspective camera calibrated so layers at `z = 0` fill the normalized viewport
/// (`X ∈ [-aspect, +aspect], Y ∈ [-1, +1]`) 1:1 regardless of FOV (`15°...120°`).
public struct PerspectiveCamera: Sendable, Equatable {
    public static let minFOVDegrees: Double = 15.0
    public static let maxFOVDegrees: Double = 120.0

    public var fovDegrees: Double
    public var nearZ: Float
    public var farZ: Float

    public init(
        fovDegrees: Double = 55.0,
        nearZ: Float = 0.05,
        farZ: Float = 100.0
    ) {
        self.fovDegrees = min(max(fovDegrees, Self.minFOVDegrees), Self.maxFOVDegrees)
        self.nearZ = max(0.001, nearZ)
        self.farZ = max(self.nearZ + 1.0, farZ)
    }

    public var cameraDistance: Float {
        let halfFOVRadians = Float(fovDegrees) * (.pi / 180.0) * 0.5
        return 1.0 / tan(halfFOVRadians)
    }

    public func viewProjectionMatrix(aspectRatio: Float) -> simd_float4x4 {
        let safeAspect = max(1e-4, aspectRatio)
        let f = cameraDistance
        let n = nearZ
        let far = farZ

        let proj = simd_float4x4(columns: (
            SIMD4<Float>(f / safeAspect, 0, 0, 0),
            SIMD4<Float>(0, f, 0, 0),
            SIMD4<Float>(0, 0, far / (n - far), -1),
            SIMD4<Float>(0, 0, (n * far) / (n - far), 0)
        ))
        let view = TransformMath3D.translation(x: 0, y: 0, z: -cameraDistance)
        return simd_mul(proj, view)
    }
}

/// Pure 2.5D/3D matrix builder handling movable anchors, `-3600°..+3600°` Euler angles,
/// skew/shear, aspect-fit quads, and parent/Null controller inheritance.
public enum TransformMath3D {
    public static func layerHalfExtent(layerAspect: Float, viewportAspect: Float) -> SIMD2<Float> {
        let safeLayerAspect = max(1e-4, layerAspect)
        let safeViewportAspect = max(1e-4, viewportAspect)
        let fitScale = min(safeViewportAspect / safeLayerAspect, 1.0)
        return SIMD2<Float>(safeLayerAspect * fitScale, fitScale)
    }

    public static func evaluateLayer(
        _ layer: Layer,
        at time: MediaTime,
        gyroSample: GyroParallaxSample?,
        evaluator: PropertyEvaluator
    ) -> EvaluatedTransform3D {
        let t = layer.transform
        let sx = Float(evaluator.evaluate(t.scaleX, at: time))
        let sy = t.scaleLinked ? sx : Float(evaluator.evaluate(t.scaleY, at: time))
        let anchor = evaluator.evaluate(t.anchorPoint, at: time)

        var evaluated = EvaluatedTransform3D(
            position: SIMD3<Float>(
                Float(evaluator.evaluate(t.positionX, at: time)),
                Float(evaluator.evaluate(t.positionY, at: time)),
                Float(evaluator.evaluate(t.positionZ, at: time))
            ),
            scale: SIMD2<Float>(sx, sy),
            rotationDegrees: SIMD3<Float>(
                clampRotation(Float(evaluator.evaluate(t.rotationX, at: time))),
                clampRotation(Float(evaluator.evaluate(t.rotationY, at: time))),
                clampRotation(Float(evaluator.evaluate(t.rotationZ, at: time)))
            ),
            skewDegrees: SIMD2<Float>(
                Float(evaluator.evaluate(t.skewX, at: time)),
                Float(evaluator.evaluate(t.skewY, at: time))
            ),
            anchorPoint: SIMD2<Float>(Float(anchor.x), Float(anchor.y)),
            opacity: Float(min(max(evaluator.evaluate(layer.opacity, at: time), 0.0), 1.0))
        )

        GyroParallaxSolver.apply(to: &evaluated, link: layer.gyroParallax, sample: gyroSample)
        return evaluated
    }

    public static func localMatrix(
        from evaluated: EvaluatedTransform3D,
        layerAspect: Float,
        viewportAspect: Float
    ) -> simd_float4x4 {
        let half = layerHalfExtent(layerAspect: layerAspect, viewportAspect: viewportAspect)
        let pivot = SIMD3<Float>(
            (evaluated.anchorPoint.x - 0.5) * 2.0 * half.x,
            (0.5 - evaluated.anchorPoint.y) * 2.0 * half.y,
            0.0
        )
        let worldPos = SIMD3<Float>(
            evaluated.position.x * max(1e-4, viewportAspect),
            evaluated.position.y,
            evaluated.position.z
        )

        let tInvPivot = translation(x: -pivot.x, y: -pivot.y, z: 0.0)
        let tFinal = translation(
            x: worldPos.x + pivot.x,
            y: worldPos.y + pivot.y,
            z: worldPos.z
        )

        let s = scale(x: evaluated.scale.x, y: evaluated.scale.y, z: 1.0)
        let sh = shear(
            skewXRadians: radians(evaluated.skewDegrees.x),
            skewYRadians: radians(evaluated.skewDegrees.y)
        )
        let rx = rotationX(radians(evaluated.rotationDegrees.x))
        let ry = rotationY(radians(evaluated.rotationDegrees.y))
        let rz = rotationZ(radians(evaluated.rotationDegrees.z))

        let rzyx = simd_mul(rz, simd_mul(ry, rx))
        let body = simd_mul(rzyx, simd_mul(sh, s))
        return simd_mul(tFinal, simd_mul(body, tInvPivot))
    }

    public static func worldTransform(
        for layerID: LayerID,
        in composition: MultiLayerComposition,
        at time: MediaTime,
        layerAspectByID: [LayerID: Float],
        viewportAspect: Float,
        gyroSample: GyroParallaxSample?,
        evaluator: PropertyEvaluator = PropertyEvaluator()
    ) -> (worldMatrix: simd_float4x4, effectiveOpacity: Float, anchorPoint: SIMD2<Float>) {
        guard let chain = composition.ancestryChain(for: layerID), !chain.isEmpty else {
            return (matrix_identity_float4x4, 1.0, SIMD2<Float>(0.5, 0.5))
        }

        var accumulatedMatrix = matrix_identity_float4x4
        var accumulatedOpacity: Float = 1.0
        var leafAnchor = SIMD2<Float>(0.5, 0.5)

        for layer in chain {
            let evaluated = evaluateLayer(layer, at: time, gyroSample: gyroSample, evaluator: evaluator)
            let aspect = layerAspectByID[layer.id] ?? viewportAspect
            let local = localMatrix(from: evaluated, layerAspect: aspect, viewportAspect: viewportAspect)
            accumulatedMatrix = simd_mul(accumulatedMatrix, local)
            accumulatedOpacity *= evaluated.opacity
            leafAnchor = evaluated.anchorPoint
        }
        return (accumulatedMatrix, min(max(accumulatedOpacity, 0.0), 1.0), leafAnchor)
    }

    // MARK: - Elementary Matrix Constructors

    public static func translation(x: Float, y: Float, z: Float) -> simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(x, y, z, 1)
        ))
    }

    public static func scale(x: Float, y: Float, z: Float) -> simd_float4x4 {
        simd_float4x4(columns: (
            SIMD4<Float>(x, 0, 0, 0),
            SIMD4<Float>(0, y, 0, 0),
            SIMD4<Float>(0, 0, z, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    public static func shear(skewXRadians: Float, skewYRadians: Float) -> simd_float4x4 {
        let kx = tan(min(max(skewXRadians, -1.45), 1.45))
        let ky = tan(min(max(skewYRadians, -1.45), 1.45))
        return simd_float4x4(columns: (
            SIMD4<Float>(1, ky, 0, 0),
            SIMD4<Float>(kx, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    public static func rotationX(_ rad: Float) -> simd_float4x4 {
        let c = cos(rad)
        let s = sin(rad)
        return simd_float4x4(columns: (
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, c, s, 0),
            SIMD4<Float>(0, -s, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    public static func rotationY(_ rad: Float) -> simd_float4x4 {
        let c = cos(rad)
        let s = sin(rad)
        return simd_float4x4(columns: (
            SIMD4<Float>(c, 0, -s, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(s, 0, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    public static func rotationZ(_ rad: Float) -> simd_float4x4 {
        let c = cos(rad)
        let s = sin(rad)
        return simd_float4x4(columns: (
            SIMD4<Float>(c, s, 0, 0),
            SIMD4<Float>(-s, c, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }

    public static func radians(_ degrees: Float) -> Float {
        degrees * (.pi / 180.0)
    }

    private static func clampRotation(_ degrees: Float) -> Float {
        min(max(degrees, -3600.0), 3600.0)
    }
}
