import Foundation

/// Named timeline span (often aligned to beat markers) used for hands-free camera auto-stop
/// and quick section editing.
public struct TimelineSection: Sendable, Codable, Hashable {
    public var id: TimelineSectionID
    public var name: String
    public var range: MediaTimeRange
    public var colorHex: String?

    public init(
        id: TimelineSectionID = TimelineSectionID(),
        name: String,
        range: MediaTimeRange,
        colorHex: String? = nil
    ) {
        self.id = id
        self.name = name
        self.range = range
        self.colorHex = colorHex
    }
}

/// Root timeline holding sequential video clips, multi-track audio, beat markers, and FFT modifiers.
public struct Timeline: Sendable, Codable, Hashable {
    public var clips: [TimelineClip]
    public var audioTracks: [AudioTrack]
    public var beatMarkers: [BeatMarker]
    public var sections: [TimelineSection]
    public var audioMixer: AudioMixerSettings
    public var audioModifiers: [AudioReactiveModifier]
    public var magneticBeatSnapEnabled: Bool

    public init(
        clips: [TimelineClip] = [],
        audioTracks: [AudioTrack] = [],
        beatMarkers: [BeatMarker] = [],
        sections: [TimelineSection] = [],
        audioMixer: AudioMixerSettings = AudioMixerSettings(),
        audioModifiers: [AudioReactiveModifier] = [],
        magneticBeatSnapEnabled: Bool = true
    ) {
        self.clips = clips
        self.audioTracks = audioTracks
        self.beatMarkers = beatMarkers.sorted { $0.time < $1.time }
        self.sections = sections
        self.audioMixer = audioMixer
        self.audioModifiers = audioModifiers
        self.magneticBeatSnapEnabled = magneticBeatSnapEnabled
    }

    public var totalDuration: MediaTime {
        var maxEnd = MediaTime.zero
        for clip in clips {
            maxEnd = MediaTime.max(maxEnd, clip.timelineRange.end)
        }
        for track in audioTracks {
            for audioClip in track.clips {
                let audioEnd = audioClip.timelineStart + MediaTime(
                    seconds: audioClip.sourceRange.duration.seconds / audioClip.speed
                )
                maxEnd = MediaTime.max(maxEnd, audioEnd)
            }
        }
        return maxEnd
    }
}
