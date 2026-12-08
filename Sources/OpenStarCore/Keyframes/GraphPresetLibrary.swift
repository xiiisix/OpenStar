import Foundation

public enum GraphPresetCategory: String, Sendable, Codable, Hashable, CaseIterable {
    case basic
    case exponential
    case circular
    case overshoot
    case physics
    case velocityEdit
    case userCustom
}

/// Reusable easing preset displayed in the Graph Library and exportable via QR codes.
public struct GraphPreset: Sendable, Codable, Hashable {
    public var id: GraphPresetID
    public var name: String
    public var category: GraphPresetCategory
    public var easing: EasingKind
    public var isBuiltIn: Bool
    public var createdAt: Date

    public init(
        id: GraphPresetID = GraphPresetID(),
        name: String,
        category: GraphPresetCategory,
        easing: EasingKind,
        isBuiltIn: Bool = false,
        createdAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.easing = easing
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
    }
}

/// Authoritative library of Video Star-style built-in Bezier, Elastic, Bounce, and Step curves
/// plus one-tap graph manipulation helpers.
public enum GraphPresetLibrary {
    public static let builtInPresets: [GraphPreset] = [
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000001")!),
            name: "Linear",
            category: .basic,
            easing: .linear,
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000002")!),
            name: "Ease In",
            category: .basic,
            easing: .cubicBezier(.easeIn),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000003")!),
            name: "Ease Out",
            category: .basic,
            easing: .cubicBezier(.easeOut),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000004")!),
            name: "Ease In-Out",
            category: .basic,
            easing: .cubicBezier(.easeInOut),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000005")!),
            name: "Exponential In",
            category: .exponential,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.70, y1: 0.0, x2: 0.84, y2: 0.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000006")!),
            name: "Exponential Out",
            category: .exponential,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.16, y1: 1.0, x2: 0.30, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000007")!),
            name: "Exponential In-Out",
            category: .exponential,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.87, y1: 0.0, x2: 0.13, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000008")!),
            name: "Circular In",
            category: .circular,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.55, y1: 0.0, x2: 1.0, y2: 0.45)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000009")!),
            name: "Circular Out",
            category: .circular,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.0, y1: 0.55, x2: 0.45, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000010")!),
            name: "Circular In-Out",
            category: .circular,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.85, y1: 0.0, x2: 0.15, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000011")!),
            name: "Back / Overshoot In",
            category: .overshoot,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.36, y1: 0.0, x2: 0.66, y2: -0.45)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000012")!),
            name: "Back / Overshoot Out",
            category: .overshoot,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000013")!),
            name: "Back / Overshoot In-Out",
            category: .overshoot,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.68, y1: -0.45, x2: 0.32, y2: 1.45)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000014")!),
            name: "Elastic In",
            category: .physics,
            easing: .elastic(amplitude: 1.0, period: 0.35, direction: .in),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000015")!),
            name: "Elastic Out",
            category: .physics,
            easing: .elastic(amplitude: 1.0, period: 0.35, direction: .out),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000016")!),
            name: "Bounce Out",
            category: .physics,
            easing: .bounce(bounces: 4, bounciness: 0.55, direction: .out),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000017")!),
            name: "Whip-Pan",
            category: .velocityEdit,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.08, y1: 0.96, x2: 0.14, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000018")!),
            name: "Snap",
            category: .velocityEdit,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.92, y1: 0.0, x2: 0.08, y2: 1.0)),
            isBuiltIn: true
        ),
        GraphPreset(
            id: GraphPresetID(UUID(uuidString: "00000001-0001-0001-0001-000000000019")!),
            name: "Step / Hold",
            category: .basic,
            easing: .stepHold,
            isBuiltIn: true
        )
    ]

    public static func preset(named name: String) -> GraphPreset? {
        builtInPresets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

/// Pure functional operations backing Video Star's Copy/Paste/Invert/Mirror/Apply-All graph toolbar.
public enum GraphClipboardOps {
    public static func copyGraph<V: Sendable & Codable & Hashable>(
        from property: AnimatableProperty<V>,
        keyframeIndex: Int
    ) -> EasingKind? {
        guard property.keyframes.indices.contains(keyframeIndex) else { return nil }
        return property.keyframes[keyframeIndex].easingOut
    }

    public static func pasteGraph<V: Sendable & Codable & Hashable>(
        _ easing: EasingKind,
        into property: inout AnimatableProperty<V>,
        keyframeIndex: Int
    ) {
        property.setEasing(easing, atKeyframeIndex: keyframeIndex)
    }

    public static func invertGraph<V: Sendable & Codable & Hashable>(
        in property: inout AnimatableProperty<V>,
        keyframeIndex: Int
    ) {
        guard property.keyframes.indices.contains(keyframeIndex) else { return }
        property.keyframes[keyframeIndex].easingOut = property.keyframes[keyframeIndex].easingOut.inverted()
    }

    public static func mirrorGraph<V: Sendable & Codable & Hashable>(
        in property: inout AnimatableProperty<V>,
        keyframeIndex: Int
    ) {
        guard property.keyframes.indices.contains(keyframeIndex) else { return }
        property.keyframes[keyframeIndex].easingOut = property.keyframes[keyframeIndex].easingOut.mirrored()
    }

    public static func applyGraphToAll<V: Sendable & Codable & Hashable>(
        _ easing: EasingKind,
        in property: inout AnimatableProperty<V>
    ) {
        property.applyEasingToAll(easing)
    }
}
