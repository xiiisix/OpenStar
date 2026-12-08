import Foundation

public struct AudioClip: Sendable, Codable, Hashable {
    public var id: AudioClipID
    public var name: String
    public var assetID: AssetID
    public var timelineStart: MediaTime
    public var sourceRange: MediaTimeRange
    /// Linear volume (`0.0...2.0`, `1.0` = unity gain).
    public var volume: AnimatableProperty<Double>
    /// Stereo pan (`-1.0` Left to `+1.0` Right).
    public var pan: AnimatableProperty<Double>
    public var fadeInDuration: MediaTime
    public var fadeOutDuration: MediaTime
    public var speed: Double
    public var isVoiceover: Bool
    /// Set when audio was extracted from a timeline video clip.
    public var extractedFromClipID: ClipID?
    public var effects: [AudioEffectInstance]

    public init(
        id: AudioClipID = AudioClipID(),
        name: String,
        assetID: AssetID,
        timelineStart: MediaTime = .zero,
        sourceRange: MediaTimeRange,
        volume: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        pan: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        fadeInDuration: MediaTime = .zero,
        fadeOutDuration: MediaTime = .zero,
        speed: Double = 1.0,
        isVoiceover: Bool = false,
        extractedFromClipID: ClipID? = nil,
        effects: [AudioEffectInstance] = []
    ) {
        self.id = id
        self.name = name
        self.assetID = assetID
        self.timelineStart = timelineStart
        self.sourceRange = sourceRange
        self.volume = volume
        self.pan = pan
        self.fadeInDuration = fadeInDuration
        self.fadeOutDuration = fadeOutDuration
        self.speed = max(0.1, speed)
        self.isVoiceover = isVoiceover
        self.extractedFromClipID = extractedFromClipID
        self.effects = effects
    }
}

public enum AudioTrackRole: String, Sendable, Codable, Hashable, CaseIterable {
    case music
    case voiceover
    case extractedVideoAudio
    case sfx
}

public struct AudioTrack: Sendable, Codable, Hashable {
    public var id: AudioTrackID
    public var name: String
    public var role: AudioTrackRole
    public var isMuted: Bool
    public var isSolo: Bool
    public var volume: AnimatableProperty<Double>
    public var pan: AnimatableProperty<Double>
    public var clips: [AudioClip]
    public var effects: [AudioEffectInstance]

    public init(
        id: AudioTrackID = AudioTrackID(),
        name: String,
        role: AudioTrackRole = .music,
        isMuted: Bool = false,
        isSolo: Bool = false,
        volume: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        pan: AnimatableProperty<Double> = AnimatableProperty(baseValue: 0.0),
        clips: [AudioClip] = [],
        effects: [AudioEffectInstance] = []
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.isMuted = isMuted
        self.isSolo = isSolo
        self.volume = volume
        self.pan = pan
        self.clips = clips
        self.effects = effects
    }
}

public struct AudioMixerSettings: Sendable, Codable, Hashable {
    public var masterVolume: Double
    public var masterLimiterEnabled: Bool
    public var masterLimiterCeilingDB: Double

    public init(
        masterVolume: Double = 1.0,
        masterLimiterEnabled: Bool = true,
        masterLimiterCeilingDB: Double = -0.3
    ) {
        self.masterVolume = min(max(masterVolume, 0.0), 2.0)
        self.masterLimiterEnabled = masterLimiterEnabled
        self.masterLimiterCeilingDB = min(max(masterLimiterCeilingDB, -12.0), 0.0)
    }
}
