import Foundation

/// FFT spectrum bands computed via `Accelerate/vDSP` for audio-reactive animation linking.
public enum FrequencyBand: String, Sendable, Codable, Hashable, CaseIterable {
    /// 20–60 Hz
    case subBass
    /// 60–250 Hz
    case bass
    /// 250 Hz–4 kHz
    case mid
    /// 4–20 kHz
    case highTreble

    public var hzRange: ClosedRange<Double> {
        switch self {
        case .subBass: return 20.0...60.0
        case .bass: return 60.0...250.0
        case .mid: return 250.0...4000.0
        case .highTreble: return 4000.0...20000.0
        }
    }

    public var displayName: String {
        switch self {
        case .subBass: return "Sub-Bass (20–60 Hz)"
        case .bass: return "Bass (60–250 Hz)"
        case .mid: return "Mid (250 Hz–4 kHz)"
        case .highTreble: return "High / Treble (4–20 kHz)"
        }
    }
}

/// Links live FFT frequency band energy to any numeric transform, opacity, or Metal shader uniform.
public struct AudioReactiveModifier: Sendable, Codable, Hashable {
    public var id: ModifierID
    public var isEnabled: Bool
    /// Optional specific audio track; `nil` analyzes the master mix.
    public var sourceAudioTrackID: AudioTrackID?
    public var band: FrequencyBand
    public var target: PropertyTargetPath
    public var minOutput: Double
    public var maxOutput: Double
    public var attackMs: Double
    public var releaseMs: Double
    public var sensitivity: Double
    public var invert: Bool

    public init(
        id: ModifierID = ModifierID(),
        isEnabled: Bool = true,
        sourceAudioTrackID: AudioTrackID? = nil,
        band: FrequencyBand = .bass,
        target: PropertyTargetPath,
        minOutput: Double = 1.0,
        maxOutput: Double = 1.25,
        attackMs: Double = 15.0,
        releaseMs: Double = 120.0,
        sensitivity: Double = 1.0,
        invert: Bool = false
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.sourceAudioTrackID = sourceAudioTrackID
        self.band = band
        self.target = target
        self.minOutput = minOutput
        self.maxOutput = maxOutput
        self.attackMs = max(1.0, attackMs)
        self.releaseMs = max(1.0, releaseMs)
        self.sensitivity = max(0.05, sensitivity)
        self.invert = invert
    }
}
