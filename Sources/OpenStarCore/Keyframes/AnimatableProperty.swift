import Foundation

/// Wraps any scalar, vector, color, point, mask path, or shader parameter so it can operate
/// either as a static value or a sorted keyframe animation track.
public struct AnimatableProperty<Value: Sendable & Codable & Hashable>: Sendable, Codable, Hashable {
    public var baseValue: Value
    public var keyframes: [Keyframe<Value>]

    public init(baseValue: Value, keyframes: [Keyframe<Value>] = []) {
        self.baseValue = baseValue
        self.keyframes = keyframes.sorted { $0.time < $1.time }
    }

    public var isAnimated: Bool {
        !keyframes.isEmpty
    }

    public mutating func upsertKeyframe(_ keyframe: Keyframe<Value>) {
        if let existingIndex = keyframes.firstIndex(where: { $0.id == keyframe.id || $0.time == keyframe.time }) {
            keyframes[existingIndex] = keyframe
        } else {
            keyframes.append(keyframe)
        }
        keyframes.sort { $0.time < $1.time }
    }

    @discardableResult
    public mutating func removeKeyframe(id: KeyframeID) -> Keyframe<Value>? {
        guard let index = keyframes.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return keyframes.remove(at: index)
    }

    /// Applies an easing curve across every outgoing segment ("Apply Graph to All Keyframes").
    public mutating func applyEasingToAll(_ easing: EasingKind) {
        for index in keyframes.indices {
            keyframes[index].easingOut = easing
        }
    }

    /// Pastes a copied easing graph onto a specific keyframe index.
    public mutating func setEasing(_ easing: EasingKind, atKeyframeIndex index: Int) {
        guard keyframes.indices.contains(index) else { return }
        keyframes[index].easingOut = easing
    }
}

public enum TransformChannel: String, Sendable, Codable, Hashable, CaseIterable {
    case positionX
    case positionY
    case positionZ
    case scaleX
    case scaleY
    case rotationX
    case rotationY
    case rotationZ
    case skewX
    case skewY
    case anchorX
    case anchorY
}

public enum CropEdge: String, Sendable, Codable, Hashable, CaseIterable {
    case top
    case bottom
    case left
    case right
}

public enum MaskChannel: String, Sendable, Codable, Hashable, CaseIterable {
    case opacity
    case feather
    case expansion
    case choke
    case rotationDegrees
    case wipeProgress
    case neonOutlineWidth
    case neonOutlineGlowRadius
}

/// Strongly typed path addressing any animatable property in the project,
/// used by Audio-Reactive FFT Modifiers, Motion Trackers, and Graph Copy/Paste.
public enum PropertyTargetPath: Sendable, Codable, Hashable {
    case layerTransform(LayerID, TransformChannel)
    case layerOpacity(LayerID)
    case layerCrop(LayerID, CropEdge)
    case maskProperty(LayerID, MaskID, MaskChannel)
    case effectMix(EffectInstanceID)
    case effectParameter(EffectInstanceID, parameterID: String)
    case audioTrackVolume(AudioTrackID)
    case audioTrackPan(AudioTrackID)
    case clipVelocity(ClipID)
    case cameraFOV
}
