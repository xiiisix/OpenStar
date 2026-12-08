import Foundation
import OpenStarCore

/// Evaluates normalized easing progress `t ∈ [0, 1] -> [minY, maxY]` (including overshoot).
public protocol EasingEvaluator: Sendable {
    func evaluate(easing: EasingKind, t: Double) -> Double
}

/// Default Newton-Raphson cubic-Bezier, elastic, bounce, and step evaluator.
public struct BaselineEasingEvaluator: EasingEvaluator {
    public init() {}

    public func evaluate(easing: EasingKind, t: Double) -> Double {
        let clampedT = min(max(t, 0.0), 1.0)
        if clampedT <= 0.0 { return 0.0 }
        if clampedT >= 1.0 { return 1.0 }

        switch easing {
        case .linear:
            return clampedT
        case .stepHold:
            return 0.0
        case .cubicBezier(let curve):
            return solveCubicBezier(curve, xTarget: clampedT)
        case .elastic(let amplitude, let period, let direction):
            return evaluateElastic(t: clampedT, amplitude: amplitude, period: period, direction: direction)
        case .bounce(let bounces, let bounciness, let direction):
            return evaluateBounce(t: clampedT, bounces: bounces, bounciness: bounciness, direction: direction)
        }
    }

    private func solveCubicBezier(_ curve: CubicBezierCurve, xTarget: Double) -> Double {
        // B_x(u) = ((ax * u + bx) * u + cx) * u
        let cx = 3.0 * curve.x1
        let bx = 3.0 * (curve.x2 - curve.x1) - cx
        let ax = 1.0 - cx - bx

        let cy = 3.0 * curve.y1
        let by = 3.0 * (curve.y2 - curve.y1) - cy
        let ay = 1.0 - cy - by

        var u = xTarget
        var low = 0.0
        var high = 1.0

        for _ in 0..<10 {
            let x = ((ax * u + bx) * u + cx) * u
            let err = x - xTarget
            if abs(err) < 1e-6 {
                break
            }
            if err < 0.0 {
                low = max(low, u)
            } else {
                high = min(high, u)
            }
            let dx = (3.0 * ax * u + 2.0 * bx) * u + cx
            if abs(dx) > 1e-6 {
                let nextU = u - err / dx
                u = (nextU >= low && nextU <= high) ? nextU : 0.5 * (low + high)
            } else {
                u = 0.5 * (low + high)
            }
        }
        return ((ay * u + by) * u + cy) * u
    }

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
            amp * pow(2.0, -10.0 * x) * sin((x - s) * (2.0 * Double.pi) / p) + 1.0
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
            let count = max(1, bounces)
            if count == 4 && abs(bounciness - 0.55) < 0.15 {
                // Classic 4-bounce parabolic envelope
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

/// Evaluates `AnimatableProperty<T>` at any clip-relative `MediaTime`.
public struct PropertyEvaluator: Sendable {
    private let easingEvaluator: any EasingEvaluator

    public init(easingEvaluator: any EasingEvaluator = BaselineEasingEvaluator()) {
        self.easingEvaluator = easingEvaluator
    }

    public func evaluate(_ property: AnimatableProperty<Double>, at time: MediaTime) -> Double {
        interpolate(property, at: time) { a, b, u in
            a + (b - a) * u
        }
    }

    public func evaluate(_ property: AnimatableProperty<NormalizedPoint>, at time: MediaTime) -> NormalizedPoint {
        interpolate(property, at: time) { a, b, u in
            NormalizedPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
        }
    }

    public func evaluate(_ property: AnimatableProperty<Vector2D>, at time: MediaTime) -> Vector2D {
        interpolate(property, at: time) { a, b, u in
            Vector2D(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
        }
    }

    public func evaluate(_ property: AnimatableProperty<ColorRGBA>, at time: MediaTime) -> ColorRGBA {
        interpolate(property, at: time) { a, b, u in
            ColorRGBA(
                r: a.r + (b.r - a.r) * u,
                g: a.g + (b.g - a.g) * u,
                b: a.b + (b.b - a.b) * u,
                a: a.a + (b.a - a.a) * u
            )
        }
    }

    public func evaluate(_ property: AnimatableProperty<CropInsets>, at time: MediaTime) -> CropInsets {
        interpolate(property, at: time) { a, b, u in
            CropInsets(
                top: a.top + (b.top - a.top) * u,
                bottom: a.bottom + (b.bottom - a.bottom) * u,
                left: a.left + (b.left - a.left) * u,
                right: a.right + (b.right - a.right) * u
            )
        }
    }

    private func interpolate<T: Sendable & Codable & Hashable>(
        _ property: AnimatableProperty<T>,
        at time: MediaTime,
        lerp: (T, T, Double) -> T
    ) -> T {
        let keyframes = property.keyframes
        guard let first = keyframes.first else {
            return property.baseValue
        }
        if time <= first.time || keyframes.count == 1 {
            return first.value
        }
        guard let last = keyframes.last, time < last.time else {
            return keyframes[keyframes.count - 1].value
        }

        for idx in 0..<(keyframes.count - 1) {
            let k0 = keyframes[idx]
            let k1 = keyframes[idx + 1]
            if time >= k0.time && time <= k1.time {
                let span = (k1.time - k0.time).seconds
                guard span > 1e-9 else { return k1.value }
                let rawT = (time - k0.time).seconds / span
                let easedU = easingEvaluator.evaluate(easing: k0.easingOut, t: rawT)
                return lerp(k0.value, k1.value, easedU)
            }
        }
        return last.value
    }
}
