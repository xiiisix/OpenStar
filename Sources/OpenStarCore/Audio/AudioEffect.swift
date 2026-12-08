import Foundation

public enum ReverbPresetKind: String, Sendable, Codable, Hashable, CaseIterable {
    case smallRoom
    case mediumHall
    case cathedral
    case plate
    case tunnel
}

/// Typed DSP audio effect parameters attached to an `AudioTrack` or `AudioClip`.
public enum AudioEffectKind: Sendable, Codable, Hashable {
    /// Pitch shift in semitones (`-12.0...+12.0`).
    case pitchShifter(semitones: AnimatableProperty<Double>)
    /// Time/tempo speed multiplier (`0.25...4.0`).
    case tempoSpeed(rate: AnimatableProperty<Double>)
    case reverb(wetDryMix: AnimatableProperty<Double>, preset: ReverbPresetKind)
    case echoDelay(
        delaySeconds: AnimatableProperty<Double>,
        feedback: AnimatableProperty<Double>,
        wetDryMix: AnimatableProperty<Double>
    )
    case bassBoost(gainDB: AnimatableProperty<Double>, cutoffHz: Double)
    case radioFilter(lowPassHz: AnimatableProperty<Double>, highPassHz: AnimatableProperty<Double>)
    case robotVocoder(carrierHz: AnimatableProperty<Double>, mix: AnimatableProperty<Double>)
}

public struct AudioEffectInstance: Sendable, Codable, Hashable {
    public var id: AudioEffectID
    public var isEnabled: Bool
    public var kind: AudioEffectKind

    public init(
        id: AudioEffectID = AudioEffectID(),
        isEnabled: Bool = true,
        kind: AudioEffectKind
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.kind = kind
    }
}
