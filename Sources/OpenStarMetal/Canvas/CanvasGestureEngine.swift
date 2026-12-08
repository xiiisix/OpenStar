import Foundation
import OpenStarCore

public struct SnapConfig: Sendable, Equatable {
    public var enabled: Bool
    public var rotationSnapThresholdDegrees: Double
    public var positionSnapThreshold: Double
    public var rotationStepDegrees: Double
    public var positionLines: [Double]

    public init(
        enabled: Bool = true,
        rotationSnapThresholdDegrees: Double = 3.5,
        positionSnapThreshold: Double = 0.025,
        rotationStepDegrees: Double = 90.0,
        positionLines: [Double] = [-1.0, 0.0, 1.0]
    ) {
        self.enabled = enabled
        self.rotationSnapThresholdDegrees = max(0.0, rotationSnapThresholdDegrees)
        self.positionSnapThreshold = max(0.0, positionSnapThreshold)
        self.rotationStepDegrees = max(1.0, rotationStepDegrees)
        self.positionLines = positionLines
    }
}

public enum SnapGuideLine: Sendable, Hashable {
    case verticalCenter
    case horizontalCenter
    case verticalEdge(Double)
    case horizontalEdge(Double)
    /// Normalized detent angle (`0`, `90`, `180`, `270`).
    case angleLock(Double)
}

public enum SnapDetentEvent: Sendable, Equatable {
    case enteredGuide(SnapGuideLine)
}

public struct GestureTransformState: Sendable, Equatable {
    public var positionX: Double
    public var positionY: Double
    public var scaleX: Double
    public var scaleY: Double
    public var scaleLinked: Bool
    public var rotationZDegrees: Double
    public var anchorPoint: NormalizedPoint

    public init(
        positionX: Double = 0.0,
        positionY: Double = 0.0,
        scaleX: Double = 1.0,
        scaleY: Double = 1.0,
        scaleLinked: Bool = true,
        rotationZDegrees: Double = 0.0,
        anchorPoint: NormalizedPoint = .center
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.scaleLinked = scaleLinked
        self.rotationZDegrees = rotationZDegrees
        self.anchorPoint = anchorPoint
    }
}

public struct CanvasGestureUpdate: Sendable, Equatable {
    public var transform: GestureTransformState
    public var activeGuides: [SnapGuideLine]
    public var newDetentEvents: [SnapDetentEvent]

    public init(
        transform: GestureTransformState,
        activeGuides: [SnapGuideLine],
        newDetentEvents: [SnapDetentEvent]
    ) {
        self.transform = transform
        self.activeGuides = activeGuides
        self.newDetentEvents = newDetentEvents
    }
}

/// Stateful multi-touch gesture solver tracking raw unsnapped accumulators against snapped output,
/// preventing drift while emitting one-shot haptic detent transitions at center lines, edges,
/// and `0°/90°/180°/270°` angles.
public struct CanvasGestureEngine: Sendable {
    public var config: SnapConfig
    private var rawState: GestureTransformState
    private var previousActiveGuides: Set<SnapGuideLine>

    public init(
        config: SnapConfig = SnapConfig(),
        initialState: GestureTransformState = GestureTransformState()
    ) {
        self.config = config
        self.rawState = initialState
        self.previousActiveGuides = []
    }

    public mutating func beginGesture(initial: GestureTransformState) {
        rawState = initial
        previousActiveGuides = []
    }

    public mutating func updateSimultaneousGesture(
        translationNormalized: Vector2D,
        scaleFactor: Double,
        rotationDeltaDegrees: Double,
        isAnchorDragMode: Bool = false
    ) -> CanvasGestureUpdate {
        if isAnchorDragMode {
            rawState.anchorPoint.x = min(max(rawState.anchorPoint.x + translationNormalized.x * 0.5, 0.0), 1.0)
            rawState.anchorPoint.y = min(max(rawState.anchorPoint.y - translationNormalized.y * 0.5, 0.0), 1.0)

            var snapped = rawState
            var guides: Set<SnapGuideLine> = []
            if config.enabled {
                if abs(rawState.anchorPoint.x - 0.5) <= config.positionSnapThreshold * 0.6 {
                    snapped.anchorPoint.x = 0.5
                    guides.insert(.verticalCenter)
                }
                if abs(rawState.anchorPoint.y - 0.5) <= config.positionSnapThreshold * 0.6 {
                    snapped.anchorPoint.y = 0.5
                    guides.insert(.horizontalCenter)
                }
            }
            return finalizeUpdate(snapped: snapped, guides: guides)
        }

        // Accumulate raw transform
        rawState.positionX += translationNormalized.x
        rawState.positionY += translationNormalized.y

        let safeScale = min(max(scaleFactor, 0.2), 5.0)
        rawState.scaleX = min(max(rawState.scaleX * safeScale, 0.05), 25.0)
        if rawState.scaleLinked {
            rawState.scaleY = rawState.scaleX
        } else {
            rawState.scaleY = min(max(rawState.scaleY * safeScale, 0.05), 25.0)
        }

        rawState.rotationZDegrees = min(
            max(rawState.rotationZDegrees + rotationDeltaDegrees, -3600.0),
            3600.0
        )

        var snapped = rawState
        var guides: Set<SnapGuideLine> = []

        if config.enabled {
            if let snapX = nearestLine(for: rawState.positionX) {
                snapped.positionX = snapX
                guides.insert(snapX == 0.0 ? .verticalCenter : .verticalEdge(snapX))
            }
            if let snapY = nearestLine(for: rawState.positionY) {
                snapped.positionY = snapY
                guides.insert(snapY == 0.0 ? .horizontalCenter : .horizontalEdge(snapY))
            }

            let step = config.rotationStepDegrees
            let nearestAngle = (rawState.rotationZDegrees / step).rounded() * step
            if abs(rawState.rotationZDegrees - nearestAngle) <= config.rotationSnapThresholdDegrees {
                snapped.rotationZDegrees = min(max(nearestAngle, -3600.0), 3600.0)
                let normalized = ((nearestAngle.truncatingRemainder(dividingBy: 360.0)) + 360.0)
                    .truncatingRemainder(dividingBy: 360.0)
                guides.insert(.angleLock(normalized))
            }
        }

        return finalizeUpdate(snapped: snapped, guides: guides)
    }

    public mutating func endGesture() {
        previousActiveGuides.removeAll()
    }

    private mutating func finalizeUpdate(
        snapped: GestureTransformState,
        guides: Set<SnapGuideLine>
    ) -> CanvasGestureUpdate {
        let newlyEntered = guides.subtracting(previousActiveGuides)
        previousActiveGuides = guides

        let sortedGuides = guides.sorted { guideSortKey($0) < guideSortKey($1) }
        let detentEvents = newlyEntered
            .sorted { guideSortKey($0) < guideSortKey($1) }
            .map { SnapDetentEvent.enteredGuide($0) }

        return CanvasGestureUpdate(
            transform: snapped,
            activeGuides: sortedGuides,
            newDetentEvents: detentEvents
        )
    }

    private func nearestLine(for value: Double) -> Double? {
        var bestLine: Double?
        var bestDist = Double.greatestFiniteMagnitude
        for line in config.positionLines {
            let d = abs(value - line)
            if d <= config.positionSnapThreshold && d < bestDist {
                bestDist = d
                bestLine = line
            }
        }
        return bestLine
    }

    private func guideSortKey(_ guide: SnapGuideLine) -> String {
        switch guide {
        case .verticalCenter: return "0_vc"
        case .horizontalCenter: return "1_hc"
        case .verticalEdge(let v): return "2_ve_\(v)"
        case .horizontalEdge(let v): return "3_he_\(v)"
        case .angleLock(let deg): return "4_deg_\(deg)"
        }
    }
}
