import Foundation
import OpenStarCore
import OpenStarMetal

/// Evaluates `EffectInstance` parameter keyframes (`.float`, `.int`, `.bool`, `.point2D`, `.color`, `.enumOption`)
/// at any `MediaTime` with automatic fallback to `EffectCatalog` descriptor defaults.
public struct EffectParameterEvaluator: Sendable {
    public let easingEvaluator: any EasingEvaluator
    public let scalarEvaluator: PropertyEvaluator

    public init(easingEvaluator: any EasingEvaluator = BaselineEasingEvaluator()) {
        self.easingEvaluator = easingEvaluator
        self.scalarEvaluator = PropertyEvaluator(easingEvaluator: easingEvaluator)
    }

    public func evaluateMix(_ effect: EffectInstance, at time: MediaTime) -> Float {
        let value = scalarEvaluator.evaluate(effect.mix, at: time)
        return Float(min(max(value, 0.0), 1.0))
    }

    public func float(_ parameterID: String, in effect: EffectInstance, at time: MediaTime) -> Float {
        let resolved = evaluateValue(parameterID, in: effect, at: time)
        return Float(resolved.floatValue ?? Double(resolved.intValue ?? 0))
    }

    public func int(_ parameterID: String, in effect: EffectInstance, at time: MediaTime) -> Int {
        let resolved = evaluateValue(parameterID, in: effect, at: time)
        if let intVal = resolved.intValue { return intVal }
        if let floatVal = resolved.floatValue { return Int(floatVal.rounded()) }
        return 0
    }

    public func bool(_ parameterID: String, in effect: EffectInstance, at time: MediaTime) -> Bool {
        evaluateValue(parameterID, in: effect, at: time).boolValue ?? false
    }

    public func point2D(_ parameterID: String, in effect: EffectInstance, at time: MediaTime) -> SIMD2<Float> {
        let pt = evaluateValue(parameterID, in: effect, at: time).point2DValue ?? .center
        return SIMD2<Float>(Float(pt.x), Float(pt.y))
    }

    public func color(_ parameterID: String, in effect: EffectInstance, at time: MediaTime) -> ColorRGBA {
        evaluateValue(parameterID, in: effect, at: time).colorValue ?? .white
    }

    public func enumOption(_ parameterID: String, in effect: EffectInstance, at time: MediaTime) -> String {
        evaluateValue(parameterID, in: effect, at: time).enumOptionValue ?? ""
    }

    public func evaluateValue(
        _ parameterID: String,
        in effect: EffectInstance,
        at time: MediaTime
    ) -> EffectParameterValue {
        guard let property = effect.parameters[parameterID] else {
            return defaultValue(for: parameterID, effectID: effect.effectID)
        }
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
                let u = easingEvaluator.evaluate(easing: k0.easingOut, t: rawT)
                return interpolate(k0.value, k1.value, t: u)
            }
        }
        return last.value
    }

    private func defaultValue(for parameterID: String, effectID: EffectIdentifier) -> EffectParameterValue {
        let descriptor = EffectCatalog.descriptor(for: effectID)
        return descriptor.parameters.first(where: { $0.id == parameterID })?.defaultValue ?? .float(0.0)
    }

    private func interpolate(
        _ a: EffectParameterValue,
        _ b: EffectParameterValue,
        t: Double
    ) -> EffectParameterValue {
        switch (a, b) {
        case (.float(let x), .float(let y)):
            return .float(x + (y - x) * t)
        case (.int(let x), .int(let y)):
            return .int(Int((Double(x) + Double(y - x) * t).rounded()))
        case (.point2D(let p0), .point2D(let p1)):
            return .point2D(NormalizedPoint(
                x: p0.x + (p1.x - p0.x) * t,
                y: p0.y + (p1.y - p0.y) * t
            ))
        case (.color(let c0), .color(let c1)):
            return .color(ColorRGBA(
                r: c0.r + (c1.r - c0.r) * t,
                g: c0.g + (c1.g - c0.g) * t,
                b: c0.b + (c1.b - c0.b) * t,
                a: c0.a + (c1.a - c0.a) * t
            ))
        default:
            return t >= 1.0 ? b : a
        }
    }
}
