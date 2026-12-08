import Foundation

public enum PlaybackDirectionMode: String, Sendable, Codable, Hashable, CaseIterable {
    case forward
    case reverse
    case pingPong
}

public enum OnionSkinReferenceMode: String, Sendable, Codable, Hashable, CaseIterable {
    case previousClipEnd
    case nextClipStart
}

public struct OnionSkinOverlayConfig: Sendable, Codable, Hashable {
    public var isEnabled: Bool
    public var reference: OnionSkinReferenceMode
    public var opacity: Double

    public init(
        isEnabled: Bool = false,
        reference: OnionSkinReferenceMode = .previousClipEnd,
        opacity: Double = 0.4
    ) {
        self.isEnabled = isEnabled
        self.reference = reference
        self.opacity = min(max(opacity, 0.05), 0.95)
    }
}

public struct FreezeFrameSpec: Sendable, Codable, Hashable {
    public var holdSourceTime: MediaTime
    public var holdDuration: MediaTime

    public init(holdSourceTime: MediaTime, holdDuration: MediaTime) {
        self.holdSourceTime = holdSourceTime
        self.holdDuration = holdDuration < .zero ? .zero : holdDuration
    }
}

/// A single playable segment on the primary timeline track.
/// May reference raw media, an inline effect chain, or a baked proxy backed by a `BakeRecipe`.
public struct TimelineClip: Sendable, Codable, Hashable {
    public var id: ClipID
    public var name: String
    public var sourceAssetID: AssetID
    public var bakedAssetID: AssetID?
    /// Non-destructive recipe graph enabling Re-Effect, Re-Edit Multi-Layer, and Hot-Swap.
    public var recipeID: RecipeID?
    public var bakeState: BakeState
    public var timelineStart: MediaTime
    public var sourceRange: MediaTimeRange
    public var directionMode: PlaybackDirectionMode
    public var pingPongLoops: Int
    public var velocityCurve: VelocityCurve
    public var freezeFrame: FreezeFrameSpec?
    public var transitionOut: ClipTransition?
    public var inlineEffects: [EffectInstance]
    public var onionSkinConfig: OnionSkinOverlayConfig
    public var audioVolume: AnimatableProperty<Double>
    public var isMuted: Bool

    public init(
        id: ClipID = ClipID(),
        name: String,
        sourceAssetID: AssetID,
        bakedAssetID: AssetID? = nil,
        recipeID: RecipeID? = nil,
        bakeState: BakeState = .unbaked,
        timelineStart: MediaTime = .zero,
        sourceRange: MediaTimeRange,
        directionMode: PlaybackDirectionMode = .forward,
        pingPongLoops: Int = 1,
        velocityCurve: VelocityCurve = .identity,
        freezeFrame: FreezeFrameSpec? = nil,
        transitionOut: ClipTransition? = nil,
        inlineEffects: [EffectInstance] = [],
        onionSkinConfig: OnionSkinOverlayConfig = OnionSkinOverlayConfig(),
        audioVolume: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        isMuted: Bool = false
    ) {
        self.id = id
        self.name = name
        self.sourceAssetID = sourceAssetID
        self.bakedAssetID = bakedAssetID
        self.recipeID = recipeID
        self.bakeState = bakeState
        self.timelineStart = timelineStart
        self.sourceRange = sourceRange
        self.directionMode = directionMode
        self.pingPongLoops = max(1, pingPongLoops)
        self.velocityCurve = velocityCurve
        self.freezeFrame = freezeFrame
        self.transitionOut = transitionOut
        self.inlineEffects = inlineEffects
        self.onionSkinConfig = onionSkinConfig
        self.audioVolume = audioVolume
        self.isMuted = isMuted
    }

    /// Timeline duration accounting for ping-pong multiplier, freeze hold, and velocity estimate.
    public var timelineDuration: MediaTime {
        var baseSeconds = sourceRange.duration.seconds
        if directionMode == .pingPong {
            baseSeconds *= Double(2 * pingPongLoops)
        }
        if velocityCurve.isEnabled && !velocityCurve.points.isEmpty {
            let avgSpeed = velocityCurve.points.map(\.speedMultiplier).reduce(0.0, +)
                / Double(velocityCurve.points.count)
            if avgSpeed > 0.05 {
                baseSeconds /= avgSpeed
            }
        }
        if let freeze = freezeFrame {
            baseSeconds += freeze.holdDuration.seconds
        }
        return MediaTime(seconds: baseSeconds)
    }

    public var timelineRange: MediaTimeRange {
        MediaTimeRange(start: timelineStart, duration: timelineDuration)
    }
}
