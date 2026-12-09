import Accelerate
@preconcurrency import AVFoundation
import Foundation
import OpenStarAudio
import OpenStarCore

/// Instantaneous microphone level reading for live VU meter UI bars.
public struct VoiceoverMeterReading: Sendable, Equatable {
    public var peakLinear: Float
    public var rmsLinear: Float
    public var peakDecibels: Float

    public init(peakLinear: Float, rmsLinear: Float, peakDecibels: Float) {
        self.peakLinear = min(max(peakLinear, 0.0), 1.0)
        self.rmsLinear = min(max(rmsLinear, 0.0), 1.0)
        self.peakDecibels = peakDecibels
    }
}

/// Completed voiceover take written to disk and inserted on a `.voiceover` `AudioTrack`.
public struct VoiceoverTakeResult: Sendable, Equatable {
    public var asset: MediaAsset
    public var audioClip: AudioClip
    public var trackID: AudioTrackID
    public var fileURL: URL
    public var durationSeconds: Double

    public init(
        asset: MediaAsset,
        audioClip: AudioClip,
        trackID: AudioTrackID,
        fileURL: URL,
        durationSeconds: Double
    ) {
        self.asset = asset
        self.audioClip = audioClip
        self.trackID = trackID
        self.fileURL = fileURL
        self.durationSeconds = durationSeconds
    }
}

/// Live microphone voiceover capture engine (`AVAudioEngine` input tap + `vDSP` VU metering +
/// atomic WAV writing + automatic `.voiceover` `AudioTrack` insertion on `project.timeline`).
public final class VoiceoverRecorderEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var recordedMonoSamples: [Float] = []
    private var activeSampleRate: Double = 44_100.0
    private var isCurrentlyRecording: Bool = false
    private var recordingTimelineStart: MediaTime = .zero
    private var latestMeter = VoiceoverMeterReading(peakLinear: 0.0, rmsLinear: 0.0, peakDecibels: -80.0)
    private var onMeterUpdate: (@Sendable (VoiceoverMeterReading) -> Void)?

    public init() {}

    public var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCurrentlyRecording
    }

    public var currentMeter: VoiceoverMeterReading {
        lock.lock()
        defer { lock.unlock() }
        return latestMeter
    }

    /// Computes instantaneous peak, RMS, and dBFS (`-80...0 dB`) from PCM samples using `Accelerate/vDSP`.
    public static func computeMeter(for samples: [Float]) -> VoiceoverMeterReading {
        guard !samples.isEmpty else {
            return VoiceoverMeterReading(peakLinear: 0.0, rmsLinear: 0.0, peakDecibels: -80.0)
        }
        var peak: Float = 0.0
        var rms: Float = 0.0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        let safePeak = Swift.max(peak, 1e-4)
        let db = Swift.max(-80.0, Swift.min(0.0, 20.0 * log10(safePeak)))
        return VoiceoverMeterReading(peakLinear: peak, rmsLinear: rms, peakDecibels: db)
    }

    /// Starts live microphone capture via `AVAudioEngine` input tap at `timelineStart`.
    public func startRecording(
        at timelineStart: MediaTime,
        onMeter: (@Sendable (VoiceoverMeterReading) -> Void)? = nil
    ) throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            throw OpenStarAudioError.audioEngineConfigurationFailed(error.localizedDescription)
        }

        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(format.sampleRate)
        }

        lock.lock()
        recordedMonoSamples.removeAll(keepingCapacity: true)
        activeSampleRate = format.sampleRate
        recordingTimelineStart = timelineStart
        isCurrentlyRecording = true
        onMeterUpdate = onMeter
        engine = audioEngine
        lock.unlock()

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] pcmBuffer, _ in
            guard let self, let channelData = pcmBuffer.floatChannelData else { return }
            let count = Int(pcmBuffer.frameLength)
            guard count > 0 else { return }
            let slice = Array(UnsafeBufferPointer(start: channelData[0], count: count))
            let meter = Self.computeMeter(for: slice)

            self.lock.lock()
            let stillActive = self.isCurrentlyRecording
            if stillActive {
                self.recordedMonoSamples.append(contentsOf: slice)
                self.latestMeter = meter
            }
            let callback = self.onMeterUpdate
            self.lock.unlock()

            if stillActive {
                callback?(meter)
            }
        }

        do {
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            lock.lock()
            isCurrentlyRecording = false
            engine = nil
            lock.unlock()
            throw OpenStarAudioError.audioEngineConfigurationFailed(error.localizedDescription)
        }
    }

    /// Stops live microphone capture and finalizes the take into `project` and `projectDirectory/Media/`.
    public func stopAndAttachRecording(
        into project: inout OpenStarProject,
        projectDirectory: URL,
        clipName: String = "Voiceover"
    ) throws -> VoiceoverTakeResult {
        lock.lock()
        let activeEngine = engine
        let samples = recordedMonoSamples
        let sampleRate = activeSampleRate
        let start = recordingTimelineStart
        isCurrentlyRecording = false
        engine = nil
        recordedMonoSamples.removeAll()
        onMeterUpdate = nil
        lock.unlock()

        activeEngine?.inputNode.removeTap(onBus: 0)
        activeEngine?.stop()

        return try Self.finalizeRecording(
            monoSamples: samples,
            sampleRate: sampleRate,
            timelineStart: start,
            into: &project,
            projectDirectory: projectDirectory,
            clipName: clipName
        )
    }

    /// Cancels an active voiceover recording without modifying the project.
    public func cancelRecording() {
        lock.lock()
        let activeEngine = engine
        isCurrentlyRecording = false
        engine = nil
        recordedMonoSamples.removeAll()
        onMeterUpdate = nil
        lock.unlock()

        activeEngine?.inputNode.removeTap(onBus: 0)
        activeEngine?.stop()
    }

    /// Pure deterministic take finalizer: writes a stereo 16-bit PCM WAV into `Media/`,
    /// registers the `MediaAsset`, and appends a voiceover `AudioClip` onto a `.voiceover` track.
    public static func finalizeRecording(
        monoSamples: [Float],
        sampleRate: Double,
        timelineStart: MediaTime,
        into project: inout OpenStarProject,
        projectDirectory: URL,
        clipName: String = "Voiceover"
    ) throws -> VoiceoverTakeResult {
        guard sampleRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(sampleRate)
        }
        guard !monoSamples.isEmpty else {
            throw OpenStarAudioError.emptyAudioSignal
        }

        let stereo = StereoAudioBuffer(sampleRate: sampleRate, mono: monoSamples)
        let fileName = "voiceover_\(UUID().uuidString.prefix(8)).wav"
        let relativePath = "Media/\(fileName)"
        let fileURL = projectDirectory.appendingPathComponent(relativePath)
        try MultiTrackAudioMixerEngine.writeWAV(stereo, to: fileURL)

        let duration = MediaTime(seconds: stereo.durationSeconds)
        let asset = MediaAsset(
            kind: .audio,
            relativePath: relativePath,
            originalFilename: fileName,
            duration: duration
        )
        project.registerAsset(asset)

        let clip = AudioClip(
            name: clipName,
            assetID: asset.id,
            timelineStart: MediaTime.max(.zero, timelineStart),
            sourceRange: MediaTimeRange(start: .zero, duration: duration),
            isVoiceover: true
        )

        let trackID: AudioTrackID
        if let idx = project.timeline.audioTracks.firstIndex(where: { $0.role == .voiceover }) {
            project.timeline.audioTracks[idx].clips.append(clip)
            trackID = project.timeline.audioTracks[idx].id
        } else {
            let newTrack = AudioTrack(name: "Voiceover", role: .voiceover, clips: [clip])
            project.timeline.audioTracks.append(newTrack)
            trackID = newTrack.id
        }

        return VoiceoverTakeResult(
            asset: asset,
            audioClip: clip,
            trackID: trackID,
            fileURL: fileURL,
            durationSeconds: stereo.durationSeconds
        )
    }
}
