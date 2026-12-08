import Foundation

public enum TextAlignmentMode: String, Sendable, Codable, Hashable, CaseIterable {
    case leading
    case center
    case trailing
}

public enum TextFillStyle: Sendable, Codable, Hashable {
    case solid(ColorRGBA)
    case gradient(GradientSpec)
}

public struct TextOutlineLayer: Sendable, Codable, Hashable {
    public var color: ColorRGBA
    public var width: Double
    public var blurRadius: Double

    public init(color: ColorRGBA = .black, width: Double = 4.0, blurRadius: Double = 0.0) {
        self.color = color
        self.width = max(0.0, width)
        self.blurRadius = max(0.0, blurRadius)
    }
}

public struct TextShadowSpec: Sendable, Codable, Hashable {
    public var color: ColorRGBA
    public var offset: Vector2D
    public var blurRadius: Double

    public init(
        color: ColorRGBA = ColorRGBA(r: 0, g: 0, b: 0, a: 0.65),
        offset: Vector2D = Vector2D(x: 0.0, y: 0.02),
        blurRadius: Double = 8.0
    ) {
        self.color = color
        self.offset = offset
        self.blurRadius = max(0.0, blurRadius)
    }
}

public enum TextAnimatorKind: String, Sendable, Codable, Hashable, CaseIterable {
    case typewriter
    case wave
    case bounce
    case scale
    case rotation
    case blur
}

/// Staggered per-character text animation preset.
public struct TextCharacterAnimator: Sendable, Codable, Hashable {
    public var id: TextAnimatorID
    public var kind: TextAnimatorKind
    public var isEnabled: Bool
    public var progress: AnimatableProperty<Double>
    public var amplitude: Double
    public var frequency: Double
    public var staggerDelaySeconds: Double
    public var easing: EasingKind

    public init(
        id: TextAnimatorID = TextAnimatorID(),
        kind: TextAnimatorKind,
        isEnabled: Bool = true,
        progress: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        amplitude: Double = 1.0,
        frequency: Double = 2.0,
        staggerDelaySeconds: Double = 0.04,
        easing: EasingKind = .cubicBezier(.easeOut)
    ) {
        self.id = id
        self.kind = kind
        self.isEnabled = isEnabled
        self.progress = progress
        self.amplitude = amplitude
        self.frequency = frequency
        self.staggerDelaySeconds = max(0.0, staggerDelaySeconds)
        self.easing = easing
    }
}

/// Complete specification for 2D/3D Typography layers, custom `.ttf`/`.otf` fonts,
/// curved/arc paths, multi-layer outlines, and per-character animators.
public struct TypographySpec: Sendable, Codable, Hashable {
    public var text: String
    public var fontName: String
    public var customFontAssetID: AssetID?
    public var fontSize: AnimatableProperty<Double>
    public var alignment: TextAlignmentMode
    public var letterKerning: AnimatableProperty<Double>
    public var lineHeightMultiplier: Double
    public var fill: TextFillStyle
    public var outlines: [TextOutlineLayer]
    public var dropShadow: TextShadowSpec?
    public var extrusionDepth3D: Double
    /// Arc curvature in `[-1.0, 1.0]` (`0.0` = straight baseline).
    public var arcCurvature: AnimatableProperty<Double>
    public var perCharacterAnimators: [TextCharacterAnimator]

    public init(
        text: String,
        fontName: String = "AvenirNext-Heavy",
        customFontAssetID: AssetID? = nil,
        fontSize: AnimatableProperty<Double> = AnimatableProperty(baseValue: 72.0),
        alignment: TextAlignmentMode = .center,
        letterKerning: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        lineHeightMultiplier: Double = 1.15,
        fill: TextFillStyle = .solid(.white),
        outlines: [TextOutlineLayer] = [],
        dropShadow: TextShadowSpec? = nil,
        extrusionDepth3D: Double = 0.0,
        arcCurvature: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        perCharacterAnimators: [TextCharacterAnimator] = []
    ) {
        self.text = text
        self.fontName = fontName
        self.customFontAssetID = customFontAssetID
        self.fontSize = fontSize
        self.alignment = alignment
        self.letterKerning = letterKerning
        self.lineHeightMultiplier = max(0.5, lineHeightMultiplier)
        self.fill = fill
        self.outlines = outlines
        self.dropShadow = dropShadow
        self.extrusionDepth3D = max(0.0, extrusionDepth3D)
        self.arcCurvature = arcCurvature
        self.perCharacterAnimators = perCharacterAnimators
    }
}
