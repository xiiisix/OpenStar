import Foundation

/// Procedural Metal layer generators (Solid, Gradient, Shape, and Fractal Noise).
public enum GeneratorSpec: Sendable, Codable, Hashable {
    case solidColor(ColorRGBA)
    case gradient(GradientSpec)
    case shape(
        kind: ShapeMaskKind,
        fillColor: ColorRGBA,
        strokeColor: ColorRGBA?,
        strokeWidth: Double
    )
    case fractalNoise(
        scale: AnimatableProperty<Double>,
        octaves: Int,
        evolution: AnimatableProperty<Double>,
        colorA: ColorRGBA,
        colorB: ColorRGBA
    )
}
