import Foundation
import OpenStarCore
import OpenStarMetal

public struct CurveSamplePoint: Sendable, Codable, Hashable {
    public var t: Double
    public var y: Double
    public var speed: Double

    public init(t: Double, y: Double, speed: Double) {
        self.t = t
        self.y = y
        self.speed = speed
    }
}

/// High-precision Newton-Raphson + bisection easing solver with analytical derivative
/// evaluation, full [-0.5, +1.5] overshoot curve support, and least-squares Bezier fitting.
public struct PrecisionEasingEvaluator: EasingEvaluator, Sendable {
    public static let defaultTolerance: Double = 1e-10
    public static let maxIterations: Int = 16

    public init() {}

    public func evaluate(easing: EasingKind, t: Double) -> Double {
        evaluateWithSpeed(easing: easing, t: t).y
    }

    public func evaluateWithSpeed(easing: EasingKind, t: Double) -> (y: Double, speed: Double) {
        let clampedT = min(max(t, 0.0), 1.0)
        switch easing {
        case .linear:
            return (clampedT, 1.0)

        case .stepHold:
            return (clampedT >= 1.0 ? 1.0 : 0.0, 0.0)

        case .cubicBezier(let curve):
            let solved = solveCubicBezier(curve, xTarget: clampedT)
            return (solved.y, solved.slope)

        case .elastic(let amplitude, let period, let direction):
            if clampedT <= 0.0 { return (0.0, 0.0) }
            if clampedT >= 1.0 { return (1.0, 0.0) }
            let val = evaluateElastic(t: clampedT, amplitude: amplitude, period: period, direction: direction)
            let h = 1e-4
            let t0 = max(0.0, clampedT - h)
            let t1 = min(1.0, clampedT + h)
            let y0 = evaluateElastic(t: t0, amplitude: amplitude, period: period, direction: direction)
            let y1 = evaluateElastic(t: t1, amplitude: amplitude, period: period, direction: direction)
            return (val, (y1 - y0) / max(1e-7, t1 - t0))

        case .bounce(let bounces, let bounciness, let direction):
            if clampedT <= 0.0 { return (0.0, 0.0) }
            if clampedT >= 1.0 { return (1.0, 0.0) }
            let val = evaluateBounce(t: clampedT, bounces: bounces, bounciness: bounciness, direction: direction)
            let h = 1e-4
            let t0 = max(0.0, clampedT - h)
            let t1 = min(1.0, clampedT + h)
            let y0 = evaluateBounce(t: t0, bounces: bounces, bounciness: bounciness, direction: direction)
            let y1 = evaluateBounce(t: t1, bounces: bounces, bounciness: bounciness, direction: direction)
            return (val, (y1 - y0) / max(1e-7, t1 - t0))
        }
    }

    public func solveCubicBezier(
        _ curve: CubicBezierCurve,
        xTarget: Double
    ) -> (y: Double, slope: Double) {
        let cx = 3.0 * curve.x1
        let bx = 3.0 * (curve.x2 - curve.x1) - cx
        let ax = 1.0 - cx - bx

        let cy = 3.0 * curve.y1
        let by = 3.0 * (curve.y2 - curve.y1) - cy
        let ay = 1.0 - cy - by

        if xTarget <= 0.0 {
            let slope = cy / max(1e-7, cx)
            return (0.0, slope)
        }
        if xTarget >= 1.0 {
            let dxEnd = 3.0 * ax + 2.0 * bx + cx
            let dyEnd = 3.0 * ay + 2.0 * by + cy
            return (1.0, dyEnd / max(1e-7, abs(dxEnd)))
        }

        var u = xTarget
        var low = 0.0
        var high = 1.0

        for _ in 0..<Self.maxIterations {
            let x = ((ax * u + bx) * u + cx) * u
            let err = x - xTarget
            if abs(err) < Self.defaultTolerance {
                break
            }
            if err < 0.0 {
                low = max(low, u)
            } else {
                high = min(high, u)
            }
            let dx = (3.0 * ax * u + 2.0 * bx) * u + cx
            if abs(dx) > 1e-9 {
                let nextU = u - err / dx
                u = (nextU > low && nextU < high) ? nextU : 0.5 * (low + high)
            } else {
                u = 0.5 * (low + high)
            }
        }

        let y = ((ay * u + by) * u + cy) * u
        let dx = (3.0 * ax * u + 2.0 * bx) * u + cx
        let dy = (3.0 * ay * u + 2.0 * by) * u + cy
        let slope = dy / max(1e-7, abs(dx))
        return (y, slope)
    }

    public func sampleCurve(easing: EasingKind, steps: Int = 64) -> [CurveSamplePoint] {
        let count = max(2, steps)
        return (0...count).map { idx in
            let t = Double(idx) / Double(count)
            let result = evaluateWithSpeed(easing: easing, t: t)
            return CurveSamplePoint(t: t, y: result.y, speed: result.speed)
        }
    }

    /// Fits a normalized `CubicBezierCurve` through sampled `(t, y)` control points via
    /// chord-length parameterization and least-squares control-point projection.
    public func fitCubicBezier(from samples: [NormalizedPoint]) -> CubicBezierCurve {
        guard samples.count >= 3 else {
            return .linear
        }

        var pts = samples
        if abs(pts[0].x) > 1e-4 || abs(pts[0].y) > 1e-4 {
            pts.insert(.zero, at: 0)
        }
        if let last = pts.last, abs(last.x - 1.0) > 1e-4 || abs(last.y - 1.0) > 1e-4 {
            pts.append(NormalizedPoint(x: 1.0, y: 1.0))
        }

        var chords = [Double](repeating: 0.0, count: pts.count)
        for i in 1..<pts.count {
            let dx = pts[i].x - pts[i - 1].x
            let dy = pts[i].y - pts[i - 1].y
            chords[i] = chords[i - 1] + hypot(dx, dy)
        }
        let totalLen = chords.last ?? 1.0
        guard totalLen > 1e-9 else { return .linear }

        var m11 = 0.0
        var m12 = 0.0
        var m22 = 0.0
        var rhsX1 = 0.0
        var rhsX2 = 0.0
        var rhsY1 = 0.0
        var rhsY2 = 0.0

        for i in 1..<(pts.count - 1) {
            let u = chords[i] / totalLen
            let oneMinusU = 1.0 - u
            let a = 3.0 * oneMinusU * oneMinusU * u
            let b = 3.0 * oneMinusU * u * u
            let u3 = u * u * u

            let rx = pts[i].x - u3
            let ry = pts[i].y - u3

            m11 += a * a
            m12 += a * b
            m22 += b * b

            rhsX1 += a * rx
            rhsX2 += b * rx
            rhsY1 += a * ry
            rhsY2 += b * ry
        }

        let det = m11 * m22 - m12 * m12
        guard abs(det) > 1e-9 else {
            return .linear
        }

        let x1 = (rhsX1 * m22 - rhsX2 * m12) / det
        let x2 = (m11 * rhsX2 - m12 * rhsX1) / det
        let y1 = (rhsY1 * m22 - rhsY2 * m12) / det
        let y2 = (m11 * rhsY2 - m12 * rhsY1) / det

        return CubicBezierCurve(x1: x1, y1: y1, x2: x2, y2: y2)
    }

    // MARK: - Analytic Physics Easing

    private func evaluateElastic(
        t: Double,
        amplitude: Double,
        period: Double,
        direction: EasingDirection
    ) -> Double {
        let p = max(0.05, period)
        let amp = max(1.0, amplitude)
        let s = (p / (2.0 * Double.pi)) * asin(1.0 / amp)

        func outVal(_ x: Double) -> Double {
            if x <= 0.0 { return 0.0 }
            if x >= 1.0 { return 1.0 }
            return amp * pow(2.0, -10.0 * x) * sin((x - s) * (2.0 * Double.pi) / p) + 1.0
        }

        switch direction {
        case .out:
            return outVal(t)
        case .in:
            return 1.0 - outVal(1.0 - t)
        case .inOut:
            if t < 0.5 {
                return 0.5 * (1.0 - outVal(1.0 - 2.0 * t))
            }
            return 0.5 * (1.0 + outVal(2.0 * t - 1.0))
        }
    }

    private func evaluateBounce(
        t: Double,
        bounces: Int,
        bounciness: Double,
        direction: EasingDirection
    ) -> Double {
        func outBounce(_ x: Double) -> Double {
            if x <= 0.0 { return 0.0 }
            if x >= 1.0 { return 1.0 }
            let count = max(1, bounces)
            if count == 4 && abs(bounciness - 0.55) < 0.15 {
                let n1 = 7.5625
                let d1 = 2.75
                if x < 1.0 / d1 {
                    return n1 * x * x
                } else if x < 2.0 / d1 {
                    let t2 = x - 1.5 / d1
                    return n1 * t2 * t2 + 0.75
                } else if x < 2.5 / d1 {
                    let t2 = x - 2.25 / d1
                    return n1 * t2 * t2 + 0.9375
                } else {
                    let t2 = x - 2.625 / d1
                    return n1 * t2 * t2 + 0.984375
                }
            }
            let freq = Double(count) * Double.pi
            let decay = pow(min(max(bounciness, 0.1), 0.95), x * Double(count))
            return 1.0 - abs(cos(x * freq)) * (1.0 - x) * decay
        }

        switch direction {
        case .out:
            return outBounce(t)
        case .in:
            return 1.0 - outBounce(1.0 - t)
        case .inOut:
            if t < 0.5 {
                return 0.5 * (1.0 - outBounce(1.0 - 2.0 * t))
            }
            return 0.5 * (1.0 + outBounce(2.0 * t - 1.0))
        }
    }
}
