import Accelerate
import Foundation
import OpenStarCore
import OpenStarMetal

/// Normalized `[0.0, 1.0]` FFT band energies for a single audio analysis frame.
public struct FFTFrameEnergy: Sendable, Codable, Equatable {
    public var timeSeconds: Double
    public var subBass: Double
    public var bass: Double
    public var mid: Double
    public var highTreble: Double

    public init(
        timeSeconds: Double,
        subBass: Double,
        bass: Double,
        mid: Double,
        highTreble: Double
    ) {
        self.timeSeconds = timeSeconds
        self.subBass = min(max(subBass, 0.0), 1.0)
        self.bass = min(max(bass, 0.0), 1.0)
        self.mid = min(max(mid, 0.0), 1.0)
        self.highTreble = min(max(highTreble, 0.0), 1.0)
    }

    public func energy(for band: FrequencyBand) -> Double {
        switch band {
        case .subBass: return subBass
        case .bass: return bass
        case .mid: return mid
        case .highTreble: return highTreble
        }
    }
}

/// Pre-analyzed FFT spectrum track sampled across an audio clip or master mix.
public struct FFTAnalysisTrack: Sendable, Codable, Equatable {
    public var sampleRate: Double
    public var hopDurationSeconds: Double
    public var frames: [FFTFrameEnergy]

    public init(sampleRate: Double, hopDurationSeconds: Double, frames: [FFTFrameEnergy]) {
        self.sampleRate = sampleRate
        self.hopDurationSeconds = max(1e-4, hopDurationSeconds)
        self.frames = frames
    }

    /// Interpolates band energy linearly at any arbitrary `MediaTime`.
    public func energy(for band: FrequencyBand, at time: MediaTime) -> Double {
        guard !frames.isEmpty else { return 0.0 }
        let t = time.seconds
        if t <= frames[0].timeSeconds { return frames[0].energy(for: band) }
        if t >= frames[frames.count - 1].timeSeconds { return frames[frames.count - 1].energy(for: band) }

        let exactIndex = (t - frames[0].timeSeconds) / hopDurationSeconds
        let lowIdx = Swift.max(0, Swift.min(frames.count - 1, Int(exactIndex.rounded(.down))))
        let highIdx = Swift.min(frames.count - 1, lowIdx + 1)
        let frac = exactIndex - Double(lowIdx)
        let v0 = frames[lowIdx].energy(for: band)
        let v1 = frames[highIdx].energy(for: band)
        return v0 + (v1 - v0) * min(max(frac, 0.0), 1.0)
    }
}

/// `Accelerate/vDSP` FFT analyzer + attack/release envelope follower for `AudioReactiveModifier` linking.
public enum FFTAudioReactiveEngine {
    /// Computes normalized 4-band FFT energies across a mono PCM signal.
    public static func analyzeTrack(
        samples: [Float],
        sampleRate: Double,
        fftSize: Int = 2048,
        hopSize: Int = 512
    ) throws -> FFTAnalysisTrack {
        guard sampleRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(sampleRate)
        }
        guard !samples.isEmpty else {
            throw OpenStarAudioError.emptyAudioSignal
        }
        guard fftSize >= 64 && (fftSize & (fftSize - 1)) == 0 else {
            throw OpenStarAudioError.invalidFFTSize(fftSize)
        }

        let safeHop = Swift.max(64, hopSize)
        let log2n = vDSP_Length(round(log2(Double(fftSize))))
        guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            throw OpenStarAudioError.invalidFFTSize(fftSize)
        }
        defer { vDSP_destroy_fftsetup(fftSetup) }

        let halfN = fftSize / 2
        var window = [Float](repeating: 0.0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        var padded = [Float](repeating: 0.0, count: fftSize)
        var realp = [Float](repeating: 0.0, count: halfN)
        var imagp = [Float](repeating: 0.0, count: halfN)
        var powerMags = [Float](repeating: 0.0, count: halfN)
        var mags = [Float](repeating: 0.0, count: halfN)

        let hzPerBin = sampleRate / Double(fftSize)
        func binRange(for band: FrequencyBand) -> Range<Int> {
            let low = Swift.max(1, Int((band.hzRange.lowerBound / hzPerBin).rounded(.down)))
            let high = Swift.min(halfN, Swift.max(low + 1, Int((band.hzRange.upperBound / hzPerBin).rounded(.up))))
            return low..<high
        }

        let subRange = binRange(for: .subBass)
        let bassRange = binRange(for: .bass)
        let midRange = binRange(for: .mid)
        let trebRange = binRange(for: .highTreble)

        var rawSub: [Double] = []
        var rawBass: [Double] = []
        var rawMid: [Double] = []
        var rawTreb: [Double] = []
        var times: [Double] = []

        var offset = 0
        while offset < samples.count {
            let copyCount = Swift.min(fftSize, samples.count - offset)
            for i in 0..<copyCount {
                padded[i] = samples[offset + i] * window[i]
            }
            if copyCount < fftSize {
                for i in copyCount..<fftSize {
                    padded[i] = 0.0
                }
            }

            realp.withUnsafeMutableBufferPointer { rBuf in
                imagp.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    padded.withUnsafeBytes { rawBytes in
                        let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                        vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(halfN))
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &powerMags, 1, vDSP_Length(halfN))
                }
            }

            var count32 = Int32(halfN)
            vvsqrtf(&mags, powerMags, &count32)

            func bandRMS(_ range: Range<Int>) -> Double {
                guard !range.isEmpty else { return 0.0 }
                var sumSq: Double = 0.0
                for idx in range {
                    let v = Double(mags[idx])
                    sumSq += v * v
                }
                return sqrt(sumSq / Double(range.count))
            }

            rawSub.append(bandRMS(subRange))
            rawBass.append(bandRMS(bassRange))
            rawMid.append(bandRMS(midRange))
            rawTreb.append(bandRMS(trebRange))
            times.append(Double(offset) / sampleRate)

            offset += safeHop
        }

        // Normalize against global peak across all bands so band dominance stays physically truthful
        let globalMax = Swift.max(
            1e-6,
            Swift.max(
                rawSub.max() ?? 0.0,
                Swift.max(rawBass.max() ?? 0.0, Swift.max(rawMid.max() ?? 0.0, rawTreb.max() ?? 0.0))
            )
        )

        var frames: [FFTFrameEnergy] = []
        frames.reserveCapacity(times.count)
        for i in 0..<times.count {
            frames.append(FFTFrameEnergy(
                timeSeconds: times[i],
                subBass: rawSub[i] / globalMax,
                bass: rawBass[i] / globalMax,
                mid: rawMid[i] / globalMax,
                highTreble: rawTreb[i] / globalMax
            ))
        }

        return FFTAnalysisTrack(
            sampleRate: sampleRate,
            hopDurationSeconds: Double(safeHop) / sampleRate,
            frames: frames
        )
    }

    /// Computes a single instantaneous 4-band FFT frame for a short real-time audio buffer.
    public static func analyzeSingleFrame(
        samples: [Float],
        sampleRate: Double,
        timeSeconds: Double = 0.0,
        fftSize: Int = 1024
    ) throws -> FFTFrameEnergy {
        let track = try analyzeTrack(samples: samples, sampleRate: sampleRate, fftSize: fftSize, hopSize: fftSize)
        guard let first = track.frames.first else {
            throw OpenStarAudioError.emptyAudioSignal
        }
        return FFTFrameEnergy(
            timeSeconds: timeSeconds,
            subBass: first.subBass,
            bass: first.bass,
            mid: first.mid,
            highTreble: first.highTreble
        )
    }

    /// Evaluates an `AudioReactiveModifier` using an attack/release exponential envelope follower
    /// integrated across the `FFTAnalysisTrack` up to `time`.
    public static func evaluateModifier(
        _ modifier: AudioReactiveModifier,
        in track: FFTAnalysisTrack,
        at time: MediaTime
    ) -> Double {
        guard modifier.isEnabled, !track.frames.isEmpty else {
            return modifier.minOutput
        }

        let dtMs = track.hopDurationSeconds * 1000.0
        let attackCoeff = exp(-dtMs / max(1.0, modifier.attackMs))
        let releaseCoeff = exp(-dtMs / max(1.0, modifier.releaseMs))
        let targetSec = time.seconds

        var envelope = 0.0
        for frame in track.frames {
            let input = min(max(frame.energy(for: modifier.band) * modifier.sensitivity, 0.0), 1.0)
            if input > envelope {
                envelope = attackCoeff * envelope + (1.0 - attackCoeff) * input
            } else {
                envelope = releaseCoeff * envelope + (1.0 - releaseCoeff) * input
            }
            if frame.timeSeconds >= targetSec {
                break
            }
        }

        let shaped = modifier.invert ? (1.0 - envelope) : envelope
        return modifier.minOutput + (modifier.maxOutput - modifier.minOutput) * min(max(shaped, 0.0), 1.0)
    }

    /// Evaluates all enabled `AudioReactiveModifier`s into a lookup dictionary keyed by `PropertyTargetPath`.
    public static func evaluateAll(
        modifiers: [AudioReactiveModifier],
        at time: MediaTime,
        analysisByTrack: [AudioTrackID: FFTAnalysisTrack] = [:],
        masterAnalysis: FFTAnalysisTrack?
    ) -> [PropertyTargetPath: Double] {
        var resolved: [PropertyTargetPath: Double] = [:]
        for mod in modifiers where mod.isEnabled {
            let track: FFTAnalysisTrack?
            if let sourceID = mod.sourceAudioTrackID {
                track = analysisByTrack[sourceID] ?? masterAnalysis
            } else {
                track = masterAnalysis
            }
            guard let activeTrack = track else { continue }
            resolved[mod.target] = evaluateModifier(mod, in: activeTrack, at: time)
        }
        return resolved
    }

    /// Applies evaluated audio-reactive values onto a copy of a `MultiLayerComposition` for the
    /// current frame so `MetalCompositorEngine` renders live beat-reactive transforms & shaders.
    public static func modulatedComposition(
        _ composition: MultiLayerComposition,
        modifiers: [AudioReactiveModifier],
        at time: MediaTime,
        analysisByTrack: [AudioTrackID: FFTAnalysisTrack] = [:],
        masterAnalysis: FFTAnalysisTrack?
    ) -> MultiLayerComposition {
        let values = evaluateAll(
            modifiers: modifiers,
            at: time,
            analysisByTrack: analysisByTrack,
            masterAnalysis: masterAnalysis
        )
        guard !values.isEmpty else { return composition }

        var copy = composition
        for idx in copy.layers.indices {
            let layerID = copy.layers[idx].id

            if let opacityVal = values[.layerOpacity(layerID)] {
                copy.layers[idx].opacity = AnimatableProperty(baseValue: min(max(opacityVal, 0.0), 1.0))
            }

            for channel in TransformChannel.allCases {
                if let val = values[.layerTransform(layerID, channel)] {
                    applyTransformOverride(val, channel: channel, transform: &copy.layers[idx].transform)
                }
            }

            for fxIdx in copy.layers[idx].effects.indices {
                let fxID = copy.layers[idx].effects[fxIdx].id
                if let mixVal = values[.effectMix(fxID)] {
                    copy.layers[idx].effects[fxIdx].mix = AnimatableProperty(baseValue: min(max(mixVal, 0.0), 1.0))
                }
                for (paramID, existingProp) in copy.layers[idx].effects[fxIdx].parameters {
                    if let modVal = values[.effectParameter(fxID, parameterID: paramID)] {
                        switch existingProp.baseValue {
                        case .float:
                            copy.layers[idx].effects[fxIdx].parameters[paramID] = AnimatableProperty(baseValue: .float(modVal))
                        case .int:
                            copy.layers[idx].effects[fxIdx].parameters[paramID] = AnimatableProperty(baseValue: .int(Int(modVal.rounded())))
                        default:
                            break
                        }
                    }
                }
            }
        }
        return copy
    }

    private static func applyTransformOverride(
        _ value: Double,
        channel: TransformChannel,
        transform: inout Transform3D
    ) {
        switch channel {
        case .positionX: transform.positionX = AnimatableProperty(baseValue: value)
        case .positionY: transform.positionY = AnimatableProperty(baseValue: value)
        case .positionZ: transform.positionZ = AnimatableProperty(baseValue: value)
        case .scaleX: transform.scaleX = AnimatableProperty(baseValue: value)
        case .scaleY: transform.scaleY = AnimatableProperty(baseValue: value)
        case .rotationX: transform.rotationX = AnimatableProperty(baseValue: value)
        case .rotationY: transform.rotationY = AnimatableProperty(baseValue: value)
        case .rotationZ: transform.rotationZ = AnimatableProperty(baseValue: value)
        case .skewX: transform.skewX = AnimatableProperty(baseValue: value)
        case .skewY: transform.skewY = AnimatableProperty(baseValue: value)
        case .anchorX:
            let cur = transform.anchorPoint.baseValue
            transform.anchorPoint = AnimatableProperty(baseValue: NormalizedPoint(x: value, y: cur.y))
        case .anchorY:
            let cur = transform.anchorPoint.baseValue
            transform.anchorPoint = AnimatableProperty(baseValue: NormalizedPoint(x: cur.x, y: value))
        }
    }
}
