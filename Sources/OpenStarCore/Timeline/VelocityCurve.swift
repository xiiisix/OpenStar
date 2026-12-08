import Foundation

public enum FrameInterpolationMode: String, Sendable, Codable, Hashable, CaseIterable {
    case nearest
    case frameBlend
    /// Uses `VNGenerateOpticalFlowRequest` in Phase 5 for smooth slow-motion interpolation.
    case opticalFlow
}

public struct VelocityControlPoint: Sendable, Codable, Hashable {
    public static let minSpeed: Double = 0.0
    public static let maxSpeed: Double = 8.0

    public var id: KeyframeID
    /// Clip-relative timeline offset.
    public var time: MediaTime
    /// Playback speed multiplier (`0.0x` freeze up to `8.0x` fast-forward).
    public var speedMultiplier: Double
    public var easingOut: EasingKind

    public init(
        id: KeyframeID = KeyframeID(),
        time: MediaTime,
        speedMultiplier: Double,
        easingOut: EasingKind = .cubicBezier(.easeInOut)
    ) {
        self.id = id
        self.time = time
        self.speedMultiplier = min(max(speedMultiplier, Self.minSpeed), Self.maxSpeed)
        self.easingOut = easingOut
    }
}

/// Continuous time-remapping velocity curve (`0.0x` freeze to `8.0x` fast-forward).
public struct VelocityCurve: Sendable, Codable, Hashable {
    public static let identity = VelocityCurve(isEnabled: false, interpolation: .nearest, points: [])

    public var isEnabled: Bool
    public var interpolation: FrameInterpolationMode
    public var points: [VelocityControlPoint]

    public init(
        isEnabled: Bool = true,
        interpolation: FrameInterpolationMode = .opticalFlow,
        points: [VelocityControlPoint] = []
    ) {
        self.isEnabled = isEnabled
        self.interpolation = interpolation
        self.points = points.sorted { $0.time < $1.time }
    }

    /// Trapezoidal estimate of source media consumed over `[0, timelineDuration]`.
    public func estimateConsumedSourceSeconds(forTimelineDurationSeconds duration: Double) -> Double {
        let clampedDuration = max(0.0, duration)
        guard isEnabled, !points.isEmpty else { return clampedDuration }
        if points.count == 1 { return clampedDuration * points[0].speedMultiplier }

        var total = 0.0
        var prevTime = 0.0
        var prevSpeed = points[0].speedMultiplier

        for pt in points {
            let t = min(max(pt.time.seconds, 0.0), clampedDuration)
            if t > prevTime {
                total += 0.5 * (prevSpeed + pt.speedMultiplier) * (t - prevTime)
                prevTime = t
            }
            prevSpeed = pt.speedMultiplier
        }
        if clampedDuration > prevTime {
            total += prevSpeed * (clampedDuration - prevTime)
        }
        return total
    }
}
