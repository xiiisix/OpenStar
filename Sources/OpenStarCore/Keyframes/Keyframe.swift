import Foundation

/// Normalized cubic-Bezier easing curve with X clamped to [0, 1]
/// and Y supporting [-0.5, +1.5] for Video Star-style overshoot and anticipation graphs.
public struct CubicBezierCurve: Sendable, Codable, Hashable {
    public static let minY: Double = -0.5
    public static let maxY: Double = 1.5

    public static let linear = CubicBezierCurve(x1: 0.0, y1: 0.0, x2: 1.0, y2: 1.0)
    public static let easeIn = CubicBezierCurve(x1: 0.42, y1: 0.0, x2: 1.0, y2: 1.0)
    public static let easeOut = CubicBezierCurve(x1: 0.0, y1: 0.0, x2: 0.58, y2: 1.0)
    public static let easeInOut = CubicBezierCurve(x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)

    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.x1 = min(max(x1, 0.0), 1.0)
        self.y1 = min(max(y1, Self.minY), Self.maxY)
        self.x2 = min(max(x2, 0.0), 1.0)
        self.y2 = min(max(y2, Self.minY), Self.maxY)
    }

    /// Vertical inversion of control handles (`y' = 1 - y`), flipping curve polarity.
    public func inverted() -> CubicBezierCurve {
        CubicBezierCurve(
            x1: x1,
            y1: 1.0 - y1,
            x2: x2,
            y2: 1.0 - y2
        )
    }

    /// 180-degree symmetric mirror around `(0.5, 0.5)`: `(x', y') = (1 - x, 1 - y)` with P1 <-> P2 swapped
    /// so `f_mirrored(t) = 1 - f(1 - t)` (turns Ease-In into matching Ease-Out and vice versa).
    public func mirrored() -> CubicBezierCurve {
        CubicBezierCurve(
            x1: 1.0 - x2,
            y1: 1.0 - y2,
            x2: 1.0 - x1,
            y2: 1.0 - y1
        )
    }
}

public enum EasingDirection: String, Sendable, Codable, Hashable {
    case `in`
    case out
    case inOut
}

/// Complete easing model supporting cubic-Bezier, step/hold, elastic, and bounce curves.
public enum EasingKind: Sendable, Codable, Hashable {
    case linear
    case cubicBezier(CubicBezierCurve)
    case stepHold
    case elastic(amplitude: Double, period: Double, direction: EasingDirection)
    case bounce(bounces: Int, bounciness: Double, direction: EasingDirection)

    public func inverted() -> EasingKind {
        switch self {
        case .linear:
            return .linear
        case .cubicBezier(let curve):
            return .cubicBezier(curve.inverted())
        case .stepHold:
            return .stepHold
        case .elastic(let amplitude, let period, let direction):
            let flipped: EasingDirection = switch direction {
            case .in: .out
            case .out: .in
            case .inOut: .inOut
            }
            return .elastic(amplitude: amplitude, period: period, direction: flipped)
        case .bounce(let bounces, let bounciness, let direction):
            let flipped: EasingDirection = switch direction {
            case .in: .out
            case .out: .in
            case .inOut: .inOut
            }
            return .bounce(bounces: bounces, bounciness: bounciness, direction: flipped)
        }
    }

    public func mirrored() -> EasingKind {
        switch self {
        case .cubicBezier(let curve):
            return .cubicBezier(curve.mirrored())
        default:
            return inverted()
        }
    }
}

/// A single keyframe binding a clip-local `MediaTime` to a typed value and outgoing easing graph.
public struct Keyframe<Value: Sendable & Codable & Hashable>: Sendable, Codable, Hashable {
    public var id: KeyframeID
    public var time: MediaTime
    public var value: Value
    public var easingOut: EasingKind

    public init(
        id: KeyframeID = KeyframeID(),
        time: MediaTime,
        value: Value,
        easingOut: EasingKind = .linear
    ) {
        self.id = id
        self.time = time
        self.value = value
        self.easingOut = easingOut
    }
}
