import Foundation

/// Complete Metal compositor blend mode suite (24 compositing modes + Chroma Key & Luma Key).
public enum BlendMode: String, Sendable, Codable, Hashable, CaseIterable {
    case normal
    case dissolve
    case darken
    case multiply
    case colorBurn
    case linearBurn
    case lighten
    case screen
    case colorDodge
    case linearDodgeAdd
    case overlay
    case softLight
    case hardLight
    case vividLight
    case linearLight
    case pinLight
    case difference
    case exclusion
    case subtract
    case divide
    case hue
    case saturation
    case color
    case luminosity
    case chromaKey
    case lumaKey

    public var displayName: String {
        switch self {
        case .normal: return "Normal"
        case .dissolve: return "Dissolve"
        case .darken: return "Darken"
        case .multiply: return "Multiply"
        case .colorBurn: return "Color Burn"
        case .linearBurn: return "Linear Burn"
        case .lighten: return "Lighten"
        case .screen: return "Screen"
        case .colorDodge: return "Color Dodge"
        case .linearDodgeAdd: return "Linear Dodge (Add)"
        case .overlay: return "Overlay"
        case .softLight: return "Soft Light"
        case .hardLight: return "Hard Light"
        case .vividLight: return "Vivid Light"
        case .linearLight: return "Linear Light"
        case .pinLight: return "Pin Light"
        case .difference: return "Difference"
        case .exclusion: return "Exclusion"
        case .subtract: return "Subtract"
        case .divide: return "Divide"
        case .hue: return "Hue"
        case .saturation: return "Saturation"
        case .color: return "Color"
        case .luminosity: return "Luminosity"
        case .chromaKey: return "Chroma Key"
        case .lumaKey: return "Luma Key"
        }
    }
}

public struct ChromaKeyConfig: Sendable, Codable, Hashable {
    public var keyColor: ColorRGBA
    public var similarity: AnimatableProperty<Double>
    public var smoothness: AnimatableProperty<Double>
    public var spillSuppression: AnimatableProperty<Double>
    public var edgeFeather: AnimatableProperty<Double>

    public init(
        keyColor: ColorRGBA = ColorRGBA(r: 0.0, g: 1.0, b: 0.0, a: 1.0),
        similarity: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.35),
        smoothness: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.12),
        spillSuppression: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.6),
        edgeFeather: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.02)
    ) {
        self.keyColor = keyColor
        self.similarity = similarity
        self.smoothness = smoothness
        self.spillSuppression = spillSuppression
        self.edgeFeather = edgeFeather
    }
}

public struct LumaKeyConfig: Sendable, Codable, Hashable {
    public var threshold: AnimatableProperty<Double>
    public var tolerance: AnimatableProperty<Double>
    public var softness: AnimatableProperty<Double>
    public var invert: Bool

    public init(
        threshold: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.15),
        tolerance: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.1),
        softness: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.08),
        invert: Bool = false
    ) {
        self.threshold = threshold
        self.tolerance = tolerance
        self.softness = softness
        self.invert = invert
    }
}
