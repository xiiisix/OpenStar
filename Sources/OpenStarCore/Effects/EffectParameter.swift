import Foundation

/// Typed runtime parameter value stored inside an `EffectInstance` and serialized into `.openstar` / `OSQR1`.
public enum EffectParameterValue: Sendable, Codable, Hashable {
    case float(Double)
    case int(Int)
    case bool(Bool)
    case color(ColorRGBA)
    case point2D(NormalizedPoint)
    case enumOption(String)
    case lutReference(AssetID?)
    case string(String)

    public var floatValue: Double? {
        if case .float(let v) = self { return v }
        return nil
    }

    public var intValue: Int? {
        if case .int(let v) = self { return v }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    public var colorValue: ColorRGBA? {
        if case .color(let v) = self { return v }
        return nil
    }

    public var point2DValue: NormalizedPoint? {
        if case .point2D(let v) = self { return v }
        return nil
    }

    public var enumOptionValue: String? {
        if case .enumOption(let v) = self { return v }
        return nil
    }

    public var lutReferenceValue: AssetID? {
        if case .lutReference(let v) = self { return v }
        return nil
    }
}

public struct EnumOptionSpec: Sendable, Codable, Hashable {
    public var id: String
    public var displayName: String

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

/// Static schema metadata describing parameter type, bounds, and valid choices.
public enum EffectParameterType: Sendable, Codable, Hashable {
    case float(min: Double, max: Double, step: Double, unit: String?)
    case int(min: Int, max: Int)
    case bool
    case color(supportsAlpha: Bool)
    case point2D
    case enumOptions([EnumOptionSpec])
    case lutReference
    case text

    public func accepts(_ value: EffectParameterValue) -> Bool {
        switch (self, value) {
        case (.float(let min, let max, _, _), .float(let v)):
            return v.isFinite && v >= min && v <= max
        case (.int(let min, let max), .int(let v)):
            return v >= min && v <= max
        case (.bool, .bool):
            return true
        case (.color, .color):
            return true
        case (.point2D, .point2D(let pt)):
            return pt.x.isFinite && pt.y.isFinite
        case (.enumOptions(let options), .enumOption(let id)):
            return options.contains { $0.id == id }
        case (.lutReference, .lutReference):
            return true
        case (.text, .string):
            return true
        default:
            return false
        }
    }
}

/// Hint driving automatic SwiftUI control generation for every Metal effect uniform.
public enum EffectUIControlHint: String, Sendable, Codable, Hashable {
    case slider
    case angleDial
    case xyTouchPad
    case colorPicker
    case segmentedPicker
    case menuPicker
    case toggle
    case stepper
    case lutImporter
    case textField
}

/// Self-describing metadata for one typed uniform of an `OpenStarEffectDescriptor`.
public struct EffectParameterDescriptor: Sendable, Codable, Hashable {
    public var id: String
    public var displayName: String
    public var type: EffectParameterType
    public var defaultValue: EffectParameterValue
    public var uiHint: EffectUIControlHint
    public var isKeyframeable: Bool

    public init(
        id: String,
        displayName: String,
        type: EffectParameterType,
        defaultValue: EffectParameterValue,
        uiHint: EffectUIControlHint,
        isKeyframeable: Bool = true
    ) {
        self.id = id
        self.displayName = displayName
        self.type = type
        self.defaultValue = defaultValue
        self.uiHint = uiHint
        self.isKeyframeable = isKeyframeable
    }
}
