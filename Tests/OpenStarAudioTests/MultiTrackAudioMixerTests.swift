import AVFoundation
import XCTest
import OpenStarCore
@testable import OpenStarAudio

final class MultiTrackAudioMixerTests: XCTestCase {
    private func makeToneBuffer(frequency: Double, duration: Double = 0.4, sampleRate: Double = 44_100.0, amplitude: Float = 0.6) -> StereoAudioBuffer {
        let count = Int((duration * sampleRate).rounded())
        let step = 2.0 * Double.pi * frequency / sampleRate
        let mono = (0..<count).map { i in amplitude * Float(sin(Double(i) * step)) }
        return StereoAudioBuffer(sampleRate: sampleRate, mono: mono)
    }

    func testMultiTrackMuteSoloPanAndMasterLimiterCeiling() throws {
        let mixer = MultiTrackAudioMixerEngine()
        let assetA = AssetID()
        let assetB = AssetID()
        let assets: [AssetID: StereoAudioBuffer] = [
            assetA: makeToneBuffer(frequency: 220.0, amplitude: 0.9),
            assetB: makeToneBuffer(frequency: 880.0, amplitude: 0.9)
        ]

        // Track A panned hard left, Track B muted -> right channel should be ~0
        let trackA = AudioTrack(
            name: "Music",
            role: .music,
            isMuted: false,
            isSolo: true,
            volume: AnimatableProperty(baseValue: 1.5),
            pan: AnimatableProperty(baseValue: -1.0),
            clips: [
                AudioClip(
                    name: "Tone A",
                    assetID: assetA,
                    sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 0.4)),
                    fadeInDuration: MediaTime(seconds: 0.05),
                    fadeOutDuration: MediaTime(seconds: 0.05)
                )
            ]
        )
        let trackB = AudioTrack(
            name: "Muted Vocal",
            role: .voiceover,
            isMuted: true,
            clips: [
                AudioClip(
                    name: "Tone B",
                    assetID: assetB,
                    sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 0.4))
                )
            ]
        )

        let ceilingDB = -3.0 // ~= 0.7079 linear ceiling
        let mix = try mixer.renderOfflineMix(
            tracks: [trackA, trackB],
            assetsByID: assets,
            duration: MediaTime(seconds: 0.4),
            sampleRate: 44_100.0,
            mixerSettings: AudioMixerSettings(masterVolume: 1.5, masterLimiterEnabled: true, masterLimiterCeilingDB: ceilingDB)
        )

        let leftPeak = mix.left.map(abs).max() ?? 0.0
        let rightPeak = mix.right.map(abs).max() ?? 0.0
        XCTAssertGreaterThan(leftPeak, 0.5)
        XCTAssertLessThan(rightPeak, 0.01, "Hard-left pan should keep right channel silent")
        XCTAssertLessThanOrEqual(mix.peakAmplitude, Float(pow(10.0, ceilingDB / 20.0)) + 0.01)
    }

    func testAllSevenAudioEffectsProcessAndExportValidWAV() throws {
        let mixer = MultiTrackAudioMixerEngine()
        let base = makeToneBuffer(frequency: 330.0, duration: 0.35, sampleRate: 44_100.0, amplitude: 0.5)

        let effects: [AudioEffectKind] = [
            .pitchShifter(semitones: AnimatableProperty(baseValue: 4.0)),
            .tempoSpeed(rate: AnimatableProperty(baseValue: 1.25)),
            .reverb(wetDryMix: AnimatableProperty(baseValue: 45.0), preset: .cathedral),
            .echoDelay(
                delaySeconds: AnimatableProperty(baseValue: 0.08),
                feedback: AnimatableProperty(baseValue: 0.4),
                wetDryMix: AnimatableProperty(baseValue: 50.0)
            ),
            .bassBoost(gainDB: AnimatableProperty(baseValue: 9.0), cutoffHz: 180.0),
            .radioFilter(
                lowPassHz: AnimatableProperty(baseValue: 2600.0),
                highPassHz: AnimatableProperty(baseValue: 400.0)
            ),
            .robotVocoder(
                carrierHz: AnimatableProperty(baseValue: 90.0),
                mix: AnimatableProperty(baseValue: 0.8)
            )
        ]

        var lastProcessed = base
        for kind in effects {
            let processed = mixer.applyEffect(kind, to: base, at: .zero)
            XCTAssertGreaterThan(processed.frameCount, 100)
            XCTAssertGreaterThan(processed.peakAmplitude, 0.05)
            XCTAssertTrue(processed.left.allSatisfy(\.isFinite))
            XCTAssertTrue(processed.right.allSatisfy(\.isFinite))
            lastProcessed = processed
        }

        // Export WAV and read back via AVAudioFile + AudioWaveformAnalyzer
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("openstar-wav-\(UUID().uuidString)", isDirectory: true)
        let wavURL = tempDir.appendingPathComponent("mixdown.wav")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try MultiTrackAudioMixerEngine.writeWAV(lastProcessed, to: wavURL)
        let loaded = try MultiTrackAudioMixerEngine.loadStereoBuffer(from: wavURL)
        XCTAssertEqual(loaded.frameCount, lastProcessed.frameCount)
        XCTAssertEqual(loaded.sampleRate, 44_100.0, accuracy: 1.0)

        let waveform = try AudioWaveformAnalyzer.analyzeWaveform(url: wavURL, binCount: 32)
        XCTAssertEqual(waveform.bins.count, 32)
        XCTAssertGreaterThan(waveform.peakAmplitude, 0.05)
    }

    func testRealTimeAVAudioEngineEffectNodeConstruction() {
        let mixer = MultiTrackAudioMixerEngine()
        let instances: [AudioEffectInstance] = [
            AudioEffectInstance(kind: .pitchShifter(semitones: AnimatableProperty(baseValue: -3.0))),
            AudioEffectInstance(kind: .tempoSpeed(rate: AnimatableProperty(baseValue: 1.5))),
            AudioEffectInstance(kind: .reverb(wetDryMix: AnimatableProperty(baseValue: 30.0), preset: .plate)),
            AudioEffectInstance(kind: .echoDelay(delaySeconds: AnimatableProperty(baseValue: 0.2), feedback: AnimatableProperty(baseValue: 35.0), wetDryMix: AnimatableProperty(baseValue: 25.0))),
            AudioEffectInstance(kind: .bassBoost(gainDB: AnimatableProperty(baseValue: 6.0), cutoffHz: 150.0)),
            AudioEffectInstance(kind: .radioFilter(lowPassHz: AnimatableProperty(baseValue: 2400.0), highPassHz: AnimatableProperty(baseValue: 350.0))),
            AudioEffectInstance(kind: .robotVocoder(carrierHz: AnimatableProperty(baseValue: 80.0), mix: AnimatableProperty(baseValue: 0.5)))
        ]
        let nodes = mixer.makeRealTimeEffectNodes(for: instances)
        XCTAssertEqual(nodes.count, 7)
    }
}
