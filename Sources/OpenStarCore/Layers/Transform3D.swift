import Foundation

/// Full 2.5D & 3D layer transform controls supporting `-3600°` to `+3600°` multi-spin rotations,
/// skew/shear, linked/unlinked scale, and movable anchor points.
public struct Transform3D: Sendable, Codable, Hashable {
    /// Normalized offset from canvas center (`0.0` = center, `±1.0` = full canvas width/height).
    public var positionX: AnimatableProperty<Double>
    public var positionY: AnimatableProperty<Double>
    /// Depth along camera Z-axis (`0.0` = default camera plane).
    public var positionZ: AnimatableProperty<Double>

    public var scaleX: AnimatableProperty<Double>
    public var scaleY: AnimatableProperty<Double>
    public var scaleLinked: Bool

    /// Pitch / Yaw / Roll in degrees (`-3600°...+3600°`).
    public var rotationX: AnimatableProperty<Double>
    public var rotationY: AnimatableProperty<Double>
    public var rotationZ: AnimatableProperty<Double>

    public var skewX: AnimatableProperty<Double>
    public var skewY: AnimatableProperty<Double>

    /// Movable anchor point in normalized layer coordinates (`0.5, 0.5` = center).
    public var anchorPoint: AnimatableProperty<NormalizedPoint>

    public init(
        positionX: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        positionY: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        positionZ: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        scaleX: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        scaleY: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        scaleLinked: Bool = true,
        rotationX: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        rotationY: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        rotationZ: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        skewX: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        skewY: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        anchorPoint: AnimatableProperty<NormalizedPoint> = AnimatableProperty(baseValue: .center)
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.positionZ = positionZ
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.scaleLinked = scaleLinked
        self.rotationX = rotationX
        self.rotationY = rotationY
        self.rotationZ = rotationZ
        self.skewX = skewX
        self.skewY = skewY
        self.anchorPoint = anchorPoint
    }
}

/// Links live `CMMotionManager` device attitude/gyroscope tilt to layer 2D offset or 3D rotation.
public struct GyroParallaxLink: Sendable, Codable, Hashable {
    public var isEnabled: Bool
    public var xSensitivity: Double
    public var ySensitivity: Double
    public var tiltPitchSensitivity: Double
    public var tiltYawSensitivity: Double
    public var smoothing: Double
    public var invertAxes: Bool

    public init(
        isEnabled: Bool = true,
        xSensitivity: Double = 0.15,
        ySensitivity: Double = 0.15,
        tiltPitchSensitivity: Double = 12.0,
        tiltYawSensitivity: Double = 12.0,
        smoothing: Double = 0.2,
        invertAxes: Bool = false
    ) {
        self.isEnabled = isEnabled
        self.xSensitivity = xSensitivity
        self.ySensitivity = ySensitivity
        self.tiltPitchSensitivity = tiltPitchSensitivity
        self.tiltYawSensitivity = tiltYawSensitivity
        self.smoothing = min(max(smoothing, 0.0), 0.99)
        self.invertAxes = invertAxes
    }
}
