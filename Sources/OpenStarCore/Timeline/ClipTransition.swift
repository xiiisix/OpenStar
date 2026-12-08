import Foundation

public enum CubeFlipAxis: String, Sendable, Codable, Hashable, CaseIterable {
    case horizontal
    case vertical
}

/// All transitions between adjacent timeline clips.
public enum TransitionKind: Sendable, Codable, Hashable {
    case crossfade
    case dipToBlack
    case dipToWhite
    case directionalWipe(angleDegrees: Double)
    case slidePush(angleDegrees: Double)
    case zoomBlurWhip
    case spinWhip(clockwise: Bool)
    case cubeFlip3D(axis: CubeFlipAxis)
    case flashCut(color: ColorRGBA)
}

public struct ClipTransition: Sendable, Codable, Hashable {
    public var kind: TransitionKind
    public var duration: MediaTime
    public var easing: EasingKind

    public init(
        kind: TransitionKind = .crossfade,
        duration: MediaTime = MediaTime(seconds: 0.35),
        easing: EasingKind = .cubicBezier(.easeInOut)
    ) {
        self.kind = kind
        self.duration = duration < .zero ? .zero : duration
        self.easing = easing
    }
}
