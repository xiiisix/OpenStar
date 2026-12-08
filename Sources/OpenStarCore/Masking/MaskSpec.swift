import Foundation

public enum MaskMode: String, Sendable, Codable, Hashable, CaseIterable {
    case add
    case subtract
    case intersect
    case difference
}

public enum AIRotoscopeQuality: String, Sendable, Codable, Hashable, CaseIterable {
    case fast
    case balanced
    case accurate
}

/// Configuration for `VNGeneratePersonSegmentationRequest` AI Rotoscoping
/// with edge choke (erode/dilate), feathering, inversion, and glowing neon outline stroke.
public struct AIRotoscopeMaskConfig: Sendable, Codable, Hashable {
    public var isEnabled: Bool
    public var quality: AIRotoscopeQuality
    /// Negative values erode/choke inward; positive values dilate/expand outward (`-1.0...1.0`).
    public var choke: AnimatableProperty<Double>
    public var feather: AnimatableProperty<Double>
    public var inverted: Bool
    public var neonOutlineEnabled: Bool
    public var neonOutlineWidth: AnimatableProperty<Double>
    public var neonOutlineColor: AnimatableProperty<ColorRGBA>
    public var neonOutlineGlowRadius: AnimatableProperty<Double>

    public init(
        isEnabled: Bool = true,
        quality: AIRotoscopeQuality = .accurate,
        choke: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        feather: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.02),
        inverted: Bool = false,
        neonOutlineEnabled: Bool = false,
        neonOutlineWidth: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.015),
        neonOutlineColor: AnimatableProperty<ColorRGBA> = AnimatableProperty(baseValue: .neonCyan),
        neonOutlineGlowRadius: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.35)
    ) {
        self.isEnabled = isEnabled
        self.quality = quality
        self.choke = choke
        self.feather = feather
        self.inverted = inverted
        self.neonOutlineEnabled = neonOutlineEnabled
        self.neonOutlineWidth = neonOutlineWidth
        self.neonOutlineColor = neonOutlineColor
        self.neonOutlineGlowRadius = neonOutlineGlowRadius
    }
}

public enum ShapeMaskKind: Sendable, Codable, Hashable {
    case circle
    case roundedRectangle(cornerRadius: Double)
    /// 3 to 12 pointed star.
    case star(points: Int, innerRadiusRatio: Double)
    case heart
    case triangle
    case polygon(sides: Int)
    case linearWipe
    case radialClockWipe

    public init(sanitizedStarPoints points: Int, innerRadiusRatio: Double) {
        self = .star(points: min(max(points, 3), 12), innerRadiusRatio: min(max(innerRadiusRatio, 0.1), 0.9))
    }
}

public struct ShapeMaskConfig: Sendable, Codable, Hashable {
    public var kind: ShapeMaskKind
    public var center: AnimatableProperty<NormalizedPoint>
    public var scale: AnimatableProperty<Vector2D>
    public var rotationDegrees: AnimatableProperty<Double>
    public var feather: AnimatableProperty<Double>
    public var expansion: AnimatableProperty<Double>
    /// Used primarily for `.linearWipe` and `.radialClockWipe` (`0...1`).
    public var wipeProgress: AnimatableProperty<Double>
    public var inverted: Bool

    public init(
        kind: ShapeMaskKind = .circle,
        center: AnimatableProperty<NormalizedPoint> = AnimatableProperty(baseValue: .center),
        scale: AnimatableProperty<Vector2D> = AnimatableProperty(baseValue: Vector2D(x: 0.7, y: 0.7)),
        rotationDegrees: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        feather: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.02),
        expansion: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        wipeProgress: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.5),
        inverted: Bool = false
    ) {
        self.kind = kind
        self.center = center
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.feather = feather
        self.expansion = expansion
        self.wipeProgress = wipeProgress
        self.inverted = inverted
    }
}

public struct BezierMaskVertex: Sendable, Codable, Hashable {
    public var position: NormalizedPoint
    public var inTangent: Vector2D
    public var outTangent: Vector2D

    public init(
        position: NormalizedPoint,
        inTangent: Vector2D = .zero,
        outTangent: Vector2D = .zero
    ) {
        self.position = position
        self.inTangent = inTangent
        self.outTangent = outTangent
    }
}

public struct BezierPenPathSnapshot: Sendable, Codable, Hashable {
    public var vertices: [BezierMaskVertex]
    public var isClosed: Bool

    public init(vertices: [BezierMaskVertex] = [], isClosed: Bool = true) {
        self.vertices = vertices
        self.isClosed = isClosed
    }
}

public struct BezierPenMaskConfig: Sendable, Codable, Hashable {
    /// Keyframeable vertex snapshot supporting frame-by-frame path morphing.
    public var path: AnimatableProperty<BezierPenPathSnapshot>
    public var feather: AnimatableProperty<Double>
    public var expansion: AnimatableProperty<Double>
    public var inverted: Bool

    public init(
        path: AnimatableProperty<BezierPenPathSnapshot> = AnimatableProperty(baseValue: BezierPenPathSnapshot()),
        feather: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.01),
        expansion: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        inverted: Bool = false
    ) {
        self.path = path
        self.feather = feather
        self.expansion = expansion
        self.inverted = inverted
    }
}

public enum LayerMaskKind: Sendable, Codable, Hashable {
    case aiRotoscope(AIRotoscopeMaskConfig)
    case shape(ShapeMaskConfig)
    case bezierPen(BezierPenMaskConfig)
}

public struct LayerMask: Sendable, Codable, Hashable {
    public var id: MaskID
    public var name: String
    public var isEnabled: Bool
    public var mode: MaskMode
    public var opacity: AnimatableProperty<Double>
    public var kind: LayerMaskKind

    public init(
        id: MaskID = MaskID(),
        name: String,
        isEnabled: Bool = true,
        mode: MaskMode = .add,
        opacity: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        kind: LayerMaskKind
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.mode = mode
        self.opacity = opacity
        self.kind = kind
    }
}
