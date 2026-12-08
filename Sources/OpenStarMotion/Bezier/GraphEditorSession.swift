import Foundation
import OpenStarCore

public enum GraphHandleKind: String, Sendable, Codable, Hashable {
    case controlPoint1
    case controlPoint2
}

public struct GraphGridSnapConfig: Sendable, Codable, Hashable {
    public var isEnabled: Bool
    public var gridDivisions: Int
    public var snapRadius: Double
    public var snapToDiagonal: Bool

    public init(
        isEnabled: Bool = true,
        gridDivisions: Int = 10,
        snapRadius: Double = 0.025,
        snapToDiagonal: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.gridDivisions = max(2, gridDivisions)
        self.snapRadius = max(0.001, snapRadius)
        self.snapToDiagonal = snapToDiagonal
    }
}

/// Interactive state machine backing OpenStar's Bezier Graph Editor (handle dragging,
/// grid snapping, invert/mirror, clipboard copy/paste, undo/redo, and custom preset capture).
public struct GraphEditorSession: Sendable, Hashable {
    public static let maxHistoryCount: Int = 64

    public private(set) var easing: EasingKind
    public private(set) var activeHandle: GraphHandleKind?
    public var clipboard: EasingKind?
    public var customPresets: [GraphPreset]
    public var snapConfig: GraphGridSnapConfig

    private var undoStack: [EasingKind]
    private var redoStack: [EasingKind]
    private var dragStartSnapshot: EasingKind?

    public init(
        initialEasing: EasingKind = .cubicBezier(.easeInOut),
        customPresets: [GraphPreset] = [],
        clipboard: EasingKind? = nil,
        snapConfig: GraphGridSnapConfig = GraphGridSnapConfig()
    ) {
        self.easing = initialEasing
        self.activeHandle = nil
        self.clipboard = clipboard
        self.customPresets = customPresets
        self.snapConfig = snapConfig
        self.undoStack = []
        self.redoStack = []
        self.dragStartSnapshot = nil
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func controlPoints() -> (p1: NormalizedPoint, p2: NormalizedPoint) {
        switch easing {
        case .cubicBezier(let curve):
            return (
                NormalizedPoint(x: curve.x1, y: curve.y1),
                NormalizedPoint(x: curve.x2, y: curve.y2)
            )
        default:
            return (NormalizedPoint(x: 0.25, y: 0.25), NormalizedPoint(x: 0.75, y: 0.75))
        }
    }

    @discardableResult
    public mutating func beginDrag(
        at point: NormalizedPoint,
        hitRadius: Double = 0.08
    ) -> GraphHandleKind? {
        let handles = controlPoints()
        let d1 = hypot(point.x - handles.p1.x, point.y - handles.p1.y)
        let d2 = hypot(point.x - handles.p2.x, point.y - handles.p2.y)

        let chosen: GraphHandleKind?
        if d1 <= hitRadius && d1 <= d2 {
            chosen = .controlPoint1
        } else if d2 <= hitRadius {
            chosen = .controlPoint2
        } else {
            chosen = nil
        }

        guard let handle = chosen else {
            activeHandle = nil
            return nil
        }

        dragStartSnapshot = easing
        if case .linear = easing {
            easing = .cubicBezier(.linear)
        } else if case .stepHold = easing {
            easing = .cubicBezier(.linear)
        } else if case .elastic = easing {
            easing = .cubicBezier(.easeInOut)
        } else if case .bounce = easing {
            easing = .cubicBezier(.easeOut)
        }

        activeHandle = handle
        return handle
    }

    public mutating func updateDrag(to point: NormalizedPoint) {
        guard let handle = activeHandle else { return }
        var curve: CubicBezierCurve
        if case .cubicBezier(let existing) = easing {
            curve = existing
        } else {
            curve = .linear
        }

        let snapped = applySnap(point)
        let cx = min(max(snapped.x, 0.0), 1.0)
        let cy = min(max(snapped.y, CubicBezierCurve.minY), CubicBezierCurve.maxY)

        switch handle {
        case .controlPoint1:
            curve = CubicBezierCurve(x1: cx, y1: cy, x2: curve.x2, y2: curve.y2)
        case .controlPoint2:
            curve = CubicBezierCurve(x1: curve.x1, y1: curve.y1, x2: cx, y2: cy)
        }
        easing = .cubicBezier(curve)
    }

    public mutating func endDrag() {
        defer {
            activeHandle = nil
            dragStartSnapshot = nil
        }
        guard let snapshot = dragStartSnapshot, snapshot != easing else {
            return
        }
        recordUndoState(snapshot)
    }

    public mutating func setEasing(_ newEasing: EasingKind) {
        guard newEasing != easing else { return }
        recordUndoState(easing)
        easing = newEasing
    }

    public mutating func applyPreset(_ preset: GraphPreset) {
        setEasing(preset.easing)
    }

    public mutating func invert() {
        setEasing(easing.inverted())
    }

    public mutating func mirror() {
        setEasing(easing.mirrored())
    }

    public mutating func copyToClipboard() {
        clipboard = easing
    }

    @discardableResult
    public mutating func pasteFromClipboard() -> Bool {
        guard let clip = clipboard else { return false }
        setEasing(clip)
        return true
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(easing)
        easing = previous
        activeHandle = nil
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(easing)
        easing = next
        activeHandle = nil
        return true
    }

    @discardableResult
    public mutating func saveCustomPreset(
        name: String,
        createdAt: Date = Date()
    ) -> GraphPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = GraphPreset(
            name: trimmed.isEmpty ? "Custom Graph" : trimmed,
            category: .userCustom,
            easing: easing,
            isBuiltIn: false,
            createdAt: createdAt
        )
        customPresets.append(preset)
        return preset
    }

    public func applyToProperty<V: Sendable & Codable & Hashable>(
        _ property: inout AnimatableProperty<V>,
        keyframeIndex: Int
    ) {
        property.setEasing(easing, atKeyframeIndex: keyframeIndex)
    }

    public func applyToAllKeyframes<V: Sendable & Codable & Hashable>(
        _ property: inout AnimatableProperty<V>
    ) {
        property.applyEasingToAll(easing)
    }

    public func curvePreviewSamples(
        steps: Int = 64,
        evaluator: PrecisionEasingEvaluator = PrecisionEasingEvaluator()
    ) -> [CurveSamplePoint] {
        evaluator.sampleCurve(easing: easing, steps: steps)
    }

    // MARK: - Helpers

    private mutating func recordUndoState(_ previous: EasingKind) {
        undoStack.append(previous)
        if undoStack.count > Self.maxHistoryCount {
            undoStack.removeFirst(undoStack.count - Self.maxHistoryCount)
        }
        redoStack.removeAll()
    }

    private func applySnap(_ point: NormalizedPoint) -> NormalizedPoint {
        guard snapConfig.isEnabled else { return point }
        var x = point.x
        var y = point.y
        let step = 1.0 / Double(snapConfig.gridDivisions)

        let gridX = (x / step).rounded() * step
        if abs(x - gridX) <= snapConfig.snapRadius {
            x = gridX
        }

        let gridY = (y / step).rounded() * step
        if abs(y - gridY) <= snapConfig.snapRadius {
            y = gridY
        }

        if snapConfig.snapToDiagonal && abs(y - x) <= snapConfig.snapRadius {
            y = x
        }

        return NormalizedPoint(x: x, y: y)
    }
}
