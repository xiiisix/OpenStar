import XCTest
import OpenStarCore
import OpenStarMetal
@testable import OpenStarAudio

final class AudioWaveformAndFFTTests: XCTestCase {
    private func sineWave(frequency: Double, duration: Double, sampleRate: Double = 44_100.0, amplitude: Float = 0.8) -> [Float] {
        let count = Int((duration * sampleRate).rounded())
        let twoPiF = 2.0 * Double.pi * frequency / sampleRate
        return (0..<count).map { i in
            amplitude * Float(sin(Double(i) * twoPiF))
        }
    }

    func testWaveformRMSAndPeakAccuracyOnSineAndImpulse() throws {
        let samples = sineWave(frequency: 440.0, duration: 1.0, sampleRate: 44_100.0, amplitude: 0.5)
        let summary = try AudioWaveformAnalyzer.analyzeWaveform(
            samples: samples,
            sampleRate: 44_100.0,
            binCount: 64,
            normalize: false
        )

        XCTAssertEqual(summary.bins.count, 64)
        XCTAssertEqual(summary.peakAmplitude, 0.5, accuracy: 0.01)
        XCTAssertEqual(summary.durationSeconds, 1.0, accuracy: 1e-4)

        // RMS of sine wave with amplitude A is A / sqrt(2) ~= 0.3535
        let midBin = summary.bins[32]
        XCTAssertEqual(midBin.peak, 0.5, accuracy: 0.02)
        XCTAssertEqual(midBin.rms, 0.3535, accuracy: 0.03)
    }

    func testFFTBandSeparationAcrossAllFourFrequencyBands() throws {
        let rate = 44_100.0
        let cases: [(Double, FrequencyBand)] = [
            (40.0, .subBass),
            (120.0, .bass),
            (1_000.0, .mid),
            (8_000.0, .highTreble)
        ]

        for (freq, expectedBand) in cases {
            let signal = sineWave(frequency: freq, duration: 0.25, sampleRate: rate, amplitude: 0.9)
            let frame = try FFTAudioReactiveEngine.analyzeSingleFrame(
                samples: signal,
                sampleRate: rate,
                fftSize: 2048
            )
            let targetEnergy = frame.energy(for: expectedBand)
            XCTAssertGreaterThan(targetEnergy, 0.5, "Expected dominant energy in \(expectedBand) for \(freq)Hz")
            for other in FrequencyBand.allCases where other != expectedBand {
                XCTAssertGreaterThan(
                    targetEnergy,
                    frame.energy(for: other) * 2.0,
                    "Expected \(expectedBand) (\(targetEnergy)) to dominate \(other) (\(frame.energy(for: other))) at \(freq)Hz"
                )
            }
        }
    }

    func testSpectralFluxBeatDetectionAnd120BPMEstimation() throws {
        // Synthesize 4 seconds of crisp 120 BPM kick pulses (every 0.5s)
        let rate = 44_100.0
        let total = Int(4.0 * rate)
        var samples = [Float](repeating: 0.0, count: total)
        let beatInterval = Int(0.5 * rate)
        let pulseLen = Int(0.08 * rate)

        for beat in 0..<8 {
            let start = beat * beatInterval + Int(0.05 * rate)
            for i in 0..<pulseLen where (start + i) < total {
                let env = Float(exp(-Double(i) / (0.015 * rate)))
                let freq = 140.0 * exp(-Double(i) / (0.03 * rate)) + 45.0
                let phase = 2.0 * Double.pi * freq * Double(i) / rate
                samples[start + i] += env * Float(sin(phase)) * 0.95
            }
        }

        let detected = try AudioWaveformAnalyzer.detectBeatMarkers(
            samples: samples,
            sampleRate: rate,
            sensitivity: 1.35,
            minSpacingSeconds: 0.3
        )

        XCTAssertGreaterThanOrEqual(detected.markers.count, 6)
        let bpm = try XCTUnwrap(detected.estimatedBPM)
        XCTAssertEqual(bpm, 120.0, accuracy: 8.0)
    }

    func testAudioReactiveModifiersModulateMultiLayerComposition() throws {
        let rate = 44_100.0
        let bassSignal = sineWave(frequency: 110.0, duration: 0.5, sampleRate: rate, amplitude: 0.95)
        let analysis = try FFTAudioReactiveEngine.analyzeTrack(samples: bassSignal, sampleRate: rate, fftSize: 2048, hopSize: 512)

        let layerID = LayerID()
        let glowID = EffectInstanceID()
        let glow = EffectInstance(id: glowID, descriptor: EffectCatalog.descriptor(for: .dualKawaseGlow))
        let layer = Layer(
            id: layerID,
            name: "Reactive Performer",
            kind: .generator(.solidColor(.neonCyan)),
            effects: [glow]
        )
        let comp = MultiLayerComposition(name: "Reactive Comp", duration: MediaTime(seconds: 2.0), layers: [layer])

        let scaleMod = AudioReactiveModifier(
            band: .bass,
            target: .layerTransform(layerID, .scaleX),
            minOutput: 1.0,
            maxOutput: 1.5,
            attackMs: 5.0,
            releaseMs: 50.0
        )
        let glowMod = AudioReactiveModifier(
            band: .bass,
            target: .effectParameter(glowID, parameterID: "intensity"),
            minOutput: 0.5,
            maxOutput: 2.5,
            attackMs: 5.0,
            releaseMs: 50.0
        )

        let modulated = FFTAudioReactiveEngine.modulatedComposition(
            comp,
            modifiers: [scaleMod, glowMod],
            at: MediaTime(seconds: 0.25),
            masterAnalysis: analysis
        )

        let updatedLayer = try XCTUnwrap(modulated.layers.first)
        XCTAssertGreaterThan(updatedLayer.transform.scaleX.baseValue, 1.35)
        if case .float(let intensity)? = updatedLayer.effects.first?.parameters["intensity"]?.baseValue {
            XCTAssertGreaterThan(intensity, 1.8)
        } else {
            XCTFail("Expected modulated float intensity uniform")
        }
    }
}
