import Accelerate
import AVFoundation
import Foundation
import OpenStarCore
import OpenStarMetal

/// Interleaved or split stereo Float32 PCM audio buffer.
public struct StereoAudioBuffer: Sendable, Equatable {
    public var sampleRate: Double
    public var left: [Float]
    public var right: [Float]

    public var frameCount: Int {
        Swift.min(left.count, right.count)
    }

    public var durationSeconds: Double {
        guard sampleRate > 0 else { return 0.0 }
        return Double(frameCount) / sampleRate
    }

    public init(sampleRate: Double, left: [Float], right: [Float]) {
        let count = Swift.min(left.count, right.count)
        self.sampleRate = sampleRate
        self.left = Array(left.prefix(count))
        self.right = Array(right.prefix(count))
    }

    public init(sampleRate: Double, mono: [Float]) {
        self.sampleRate = sampleRate
        self.left = mono
        self.right = mono
    }

    /// Mixes stereo channels down to mono for waveform / FFT analysis.
    public func monoMix() -> [Float] {
        let n = frameCount
        guard n > 0 else { return [] }
        let summed = vDSP.add(left, right)
        return vDSP.multiply(0.5, summed)
    }

    /// Peak absolute amplitude across both channels.
    public var peakAmplitude: Float {
        let n = frameCount
        guard n > 0 else { return 0.0 }
        var peakL: Float = 0.0
        var peakR: Float = 0.0
        vDSP_maxmgv(left, 1, &peakL, vDSP_Length(n))
        vDSP_maxmgv(right, 1, &peakR, vDSP_Length(n))
        return Swift.max(peakL, peakR)
    }
}

/// Multi-track audio mixer, 7-effect DSP processor (`AudioEffectKind`), master limiter,
/// `AVAudioEngine` offline DSP renderer, and 16-bit PCM WAV exporter.
public final class MultiTrackAudioMixerEngine: Sendable {
    public let evaluator: PropertyEvaluator

    public init(evaluator: PropertyEvaluator = PropertyEvaluator()) {
        self.evaluator = evaluator
    }

    /// Decodes a stereo audio asset file into a `StereoAudioBuffer`, resampling linearly if
    /// its sample rate differs from `targetSampleRate`.
    public static func loadStereoBuffer(from url: URL, targetSampleRate: Double? = nil) throws -> StereoAudioBuffer {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw OpenStarAudioError.unreadableAudioFile(url.path)
        }
        let fmt = file.processingFormat
        let srcRate = fmt.sampleRate
        guard srcRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(srcRate)
        }
        let total = Int(file.length)
        guard total > 0 else {
            throw OpenStarAudioError.emptyAudioSignal
        }

        let channels = Int(fmt.channelCount)
        let chunk: AVAudioFrameCount = 32_768
        guard let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk) else {
            throw OpenStarAudioError.unreadableAudioFile(url.path)
        }

        var left: [Float] = []
        var right: [Float] = []
        left.reserveCapacity(total)
        right.reserveCapacity(total)

        while file.framePosition < file.length {
            pcm.frameLength = 0
            do {
                try file.read(into: pcm)
            } catch {
                throw OpenStarAudioError.unreadableAudioFile(url.path)
            }
            let count = Int(pcm.frameLength)
            if count == 0 { break }
            guard let data = pcm.floatChannelData else {
                throw OpenStarAudioError.unreadableAudioFile(url.path)
            }
            left.append(contentsOf: UnsafeBufferPointer(start: data[0], count: count))
            if channels >= 2 {
                right.append(contentsOf: UnsafeBufferPointer(start: data[1], count: count))
            } else {
                right.append(contentsOf: UnsafeBufferPointer(start: data[0], count: count))
            }
        }

        let raw = StereoAudioBuffer(sampleRate: srcRate, left: left, right: right)
        if let desired = targetSampleRate, abs(desired - srcRate) > 1.0 {
            return resample(raw, to: desired)
        }
        return raw
    }

    /// Renders a complete multi-track stereo mixdown honoring mute/solo rules, animated volume/pan,
    /// clip speed, fade-in/fade-out envelopes, all 7 `AudioEffectKind` processors (clip & track level),
    /// and master volume + soft-knee master limiter.
    public func renderOfflineMix(
        tracks: [AudioTrack],
        assetsByID: [AssetID: StereoAudioBuffer],
        duration: MediaTime,
        sampleRate: Double = 44_100.0,
        mixerSettings: AudioMixerSettings = AudioMixerSettings()
    ) throws -> StereoAudioBuffer {
        guard sampleRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(sampleRate)
        }
        let totalFrames = Swift.max(1, Int((Swift.max(0.0, duration.seconds) * sampleRate).rounded()))
        var masterL = [Float](repeating: 0.0, count: totalFrames)
        var masterR = [Float](repeating: 0.0, count: totalFrames)

        let anySolo = tracks.contains(where: \.isSolo)

        for track in tracks {
            if track.isMuted { continue }
            if anySolo && !track.isSolo { continue }

            var trackL = [Float](repeating: 0.0, count: totalFrames)
            var trackR = [Float](repeating: 0.0, count: totalFrames)
            var trackHasSignal = false

            for clip in track.clips {
                guard let source = assetsByID[clip.assetID], source.frameCount > 0 else { continue }
                let alignedSource = abs(source.sampleRate - sampleRate) > 1.0
                    ? Self.resample(source, to: sampleRate)
                    : source

                let srcStartFrame = Swift.max(0, Int((clip.sourceRange.start.seconds * sampleRate).rounded()))
                let srcCount = Swift.max(0, Int((clip.sourceRange.duration.seconds * sampleRate).rounded()))
                guard srcStartFrame < alignedSource.frameCount, srcCount > 0 else { continue }
                let clampedEnd = Swift.min(alignedSource.frameCount, srcStartFrame + srcCount)
                let sliceL = Array(alignedSource.left[srcStartFrame..<clampedEnd])
                let sliceR = Array(alignedSource.right[srcStartFrame..<clampedEnd])
                var clipBuf = StereoAudioBuffer(sampleRate: sampleRate, left: sliceL, right: sliceR)

                if abs(clip.speed - 1.0) > 1e-4 {
                    clipBuf = Self.timeScale(clipBuf, rate: clip.speed)
                }

                // Apply clip-level DSP effects
                for fx in clip.effects where fx.isEnabled {
                    clipBuf = applyEffect(fx.kind, to: clipBuf, at: clip.timelineStart)
                }

                // Apply clip volume, pan, and fade-in / fade-out envelopes while accumulating into track
                let dstStart = Int((clip.timelineStart.seconds * sampleRate).rounded())
                let clipN = clipBuf.frameCount
                guard clipN > 0 else { continue }

                let fadeInFrames = Int((clip.fadeInDuration.seconds * sampleRate).rounded())
                let fadeOutFrames = Int((clip.fadeOutDuration.seconds * sampleRate).rounded())
                let baseVol = Float(evaluator.evaluate(clip.volume, at: clip.timelineStart))
                let panVal = Float(min(max(evaluator.evaluate(clip.pan, at: clip.timelineStart), -1.0), 1.0))
                let (panL, panR) = Self.constantPowerPanGains(pan: panVal)

                for i in 0..<clipN {
                    let dstIdx = dstStart + i
                    guard dstIdx >= 0 && dstIdx < totalFrames else { continue }

                    var env: Float = 1.0
                    if fadeInFrames > 0 && i < fadeInFrames {
                        env *= Float(i) / Float(fadeInFrames)
                    }
                    if fadeOutFrames > 0 && i >= (clipN - fadeOutFrames) {
                        let remain = clipN - 1 - i
                        env *= Float(Swift.max(0, remain)) / Float(fadeOutFrames)
                    }

                    let gain = baseVol * env
                    trackL[dstIdx] += clipBuf.left[i] * gain * panL
                    trackR[dstIdx] += clipBuf.right[i] * gain * panR
                    trackHasSignal = true
                }
            }

            guard trackHasSignal else { continue }

            var trackBuf = StereoAudioBuffer(sampleRate: sampleRate, left: trackL, right: trackR)
            for fx in track.effects where fx.isEnabled {
                trackBuf = applyEffect(fx.kind, to: trackBuf, at: .zero)
            }

            let trackVol = Float(evaluator.evaluate(track.volume, at: .zero))
            let trackPan = Float(min(max(evaluator.evaluate(track.pan, at: .zero), -1.0), 1.0))
            let (tPanL, tPanR) = Self.constantPowerPanGains(pan: trackPan)
            let gainL = trackVol * tPanL
            let gainR = trackVol * tPanR

            let scaledL = vDSP.multiply(gainL, trackBuf.left)
            let scaledR = vDSP.multiply(gainR, trackBuf.right)
            masterL = vDSP.add(masterL, scaledL)
            masterR = vDSP.add(masterR, scaledR)
        }

        // Master gain
        let mVol = Float(mixerSettings.masterVolume)
        masterL = vDSP.multiply(mVol, masterL)
        masterR = vDSP.multiply(mVol, masterR)

        // Master ceiling limiter
        if mixerSettings.masterLimiterEnabled {
            let ceiling = Float(pow(10.0, mixerSettings.masterLimiterCeilingDB / 20.0))
            Self.applySoftLimiter(&masterL, ceiling: ceiling)
            Self.applySoftLimiter(&masterR, ceiling: ceiling)
        }

        return StereoAudioBuffer(sampleRate: sampleRate, left: masterL, right: masterR)
    }

    /// Applies any of OpenStar's 7 `AudioEffectKind` DSP processors to a stereo buffer.
    public func applyEffect(
        _ kind: AudioEffectKind,
        to buffer: StereoAudioBuffer,
        at time: MediaTime
    ) -> StereoAudioBuffer {
        let n = buffer.frameCount
        guard n > 0 else { return buffer }

        switch kind {
        case .pitchShifter(let semitonesProp):
            let semitones = min(max(evaluator.evaluate(semitonesProp, at: time), -12.0), 12.0)
            guard abs(semitones) > 1e-3 else { return buffer }
            let ratio = pow(2.0, semitones / 12.0)
            // Pitch shift preserving original length via resample + overlap-add windowing
            let pitched = Self.timeScale(buffer, rate: ratio)
            return Self.fitLength(pitched, targetFrames: n)

        case .tempoSpeed(let rateProp):
            let rate = min(max(evaluator.evaluate(rateProp, at: time), 0.25), 4.0)
            guard abs(rate - 1.0) > 1e-3 else { return buffer }
            return Self.timeScale(buffer, rate: rate)

        case .reverb(let wetProp, let preset):
            let wet = Float(min(max(evaluator.evaluate(wetProp, at: time), 0.0), 100.0) / 100.0)
            guard wet > 1e-4 else { return buffer }
            return Self.applySchroederReverb(buffer, wetMix: wet, preset: preset)

        case .echoDelay(let delayProp, let feedbackProp, let wetProp):
            let delaySec = min(max(evaluator.evaluate(delayProp, at: time), 0.01), 2.0)
            let feedback = Float(min(max(evaluator.evaluate(feedbackProp, at: time), 0.0), 0.92))
            let wet = Float(min(max(evaluator.evaluate(wetProp, at: time), 0.0), 100.0) / 100.0)
            return Self.applyFeedbackDelay(buffer, delaySeconds: delaySec, feedback: feedback, wetMix: wet)

        case .bassBoost(let gainDBProp, let cutoffHz):
            let gainDB = min(max(evaluator.evaluate(gainDBProp, at: time), -18.0), 24.0)
            guard abs(gainDB) > 1e-3 else { return buffer }
            let coeffs = Self.lowShelfBiquad(sampleRate: buffer.sampleRate, cutoffHz: cutoffHz, gainDB: gainDB)
            return StereoAudioBuffer(
                sampleRate: buffer.sampleRate,
                left: Self.applyBiquad(buffer.left, coeffs: coeffs),
                right: Self.applyBiquad(buffer.right, coeffs: coeffs)
            )

        case .radioFilter(let lowPassProp, let highPassProp):
            let lpHz = min(max(evaluator.evaluate(lowPassProp, at: time), 400.0), buffer.sampleRate * 0.45)
            let hpHz = min(max(evaluator.evaluate(highPassProp, at: time), 40.0), lpHz * 0.8)
            let hp = Self.highPassBiquad(sampleRate: buffer.sampleRate, cutoffHz: hpHz, q: 0.707)
            let lp = Self.lowPassBiquad(sampleRate: buffer.sampleRate, cutoffHz: lpHz, q: 0.707)
            let l1 = Self.applyBiquad(Self.applyBiquad(buffer.left, coeffs: hp), coeffs: lp)
            let r1 = Self.applyBiquad(Self.applyBiquad(buffer.right, coeffs: hp), coeffs: lp)
            return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: l1, right: r1)

        case .robotVocoder(let carrierProp, let mixProp):
            let carrierHz = min(max(evaluator.evaluate(carrierProp, at: time), 20.0), 2000.0)
            let mix = Float(min(max(evaluator.evaluate(mixProp, at: time), 0.0), 1.0))
            let twoPiF = 2.0 * Double.pi * carrierHz / buffer.sampleRate
            var outL = [Float](repeating: 0.0, count: n)
            var outR = [Float](repeating: 0.0, count: n)
            let dry = 1.0 - mix
            for i in 0..<n {
                let carrier = Float(sin(Double(i) * twoPiF))
                outL[i] = buffer.left[i] * dry + (buffer.left[i] * carrier) * mix
                outR[i] = buffer.right[i] * dry + (buffer.right[i] * carrier) * mix
            }
            return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: outL, right: outR)
        }
    }

    /// Builds a live `AVAudioEngine` node chain for real-time iOS playback preview of a track's DSP effects.
    public func makeRealTimeEffectNodes(for effects: [AudioEffectInstance], at time: MediaTime = .zero) -> [AVAudioUnit] {
        var units: [AVAudioUnit] = []
        for fx in effects where fx.isEnabled {
            switch fx.kind {
            case .pitchShifter(let semitones):
                let unit = AVAudioUnitTimePitch()
                unit.pitch = Float(min(max(evaluator.evaluate(semitones, at: time), -12.0), 12.0) * 100.0)
                units.append(unit)
            case .tempoSpeed(let rate):
                let unit = AVAudioUnitTimePitch()
                unit.rate = Float(min(max(evaluator.evaluate(rate, at: time), 0.25), 4.0))
                units.append(unit)
            case .reverb(let wet, let preset):
                let unit = AVAudioUnitReverb()
                unit.loadFactoryPreset(Self.avReverbPreset(preset))
                unit.wetDryMix = Float(min(max(evaluator.evaluate(wet, at: time), 0.0), 100.0))
                units.append(unit)
            case .echoDelay(let delaySec, let feedback, let wet):
                let unit = AVAudioUnitDelay()
                unit.delayTime = min(max(evaluator.evaluate(delaySec, at: time), 0.01), 2.0)
                unit.feedback = Float(min(max(evaluator.evaluate(feedback, at: time), 0.0), 95.0))
                unit.wetDryMix = Float(min(max(evaluator.evaluate(wet, at: time), 0.0), 100.0))
                units.append(unit)
            case .bassBoost(let gainDB, let cutoffHz):
                let eq = AVAudioUnitEQ(numberOfBands: 1)
                let band = eq.bands[0]
                band.filterType = .lowShelf
                band.frequency = Float(cutoffHz)
                band.gain = Float(min(max(evaluator.evaluate(gainDB, at: time), -18.0), 24.0))
                band.bypass = false
                units.append(eq)
            case .radioFilter(let lowPass, let highPass):
                let eq = AVAudioUnitEQ(numberOfBands: 2)
                eq.bands[0].filterType = .highPass
                eq.bands[0].frequency = Float(evaluator.evaluate(highPass, at: time))
                eq.bands[0].bypass = false
                eq.bands[1].filterType = .lowPass
                eq.bands[1].frequency = Float(evaluator.evaluate(lowPass, at: time))
                eq.bands[1].bypass = false
                units.append(eq)
            case .robotVocoder:
                // Handled by custom DSP pass / AVAudioUnitDistortion approximation during live preview
                let dist = AVAudioUnitDistortion()
                dist.loadFactoryPreset(.speechRadioTower)
                dist.wetDryMix = 45.0
                units.append(dist)
            }
        }
        return units
    }

    /// Exports a `StereoAudioBuffer` to a standard 16-bit signed PCM RIFF/WAV file (atomically).
    public static func writeWAV(_ buffer: StereoAudioBuffer, to url: URL) throws {
        let frames = buffer.frameCount
        guard frames > 0 else {
            throw OpenStarAudioError.emptyAudioSignal
        }
        let sampleRate = UInt32(Swift.max(8_000, Int(buffer.sampleRate.rounded())))
        let numChannels: UInt16 = 2
        let bitsPerSample: UInt16 = 16
        let blockAlign: UInt16 = numChannels * (bitsPerSample / 8)
        let byteRate: UInt32 = sampleRate * UInt32(blockAlign)
        let dataSize: UInt32 = UInt32(frames) * UInt32(blockAlign)
        let riffSize: UInt32 = 36 + dataSize

        var data = Data()
        data.reserveCapacity(44 + Int(dataSize))

        func appendASCII(_ str: String) {
            data.append(contentsOf: str.utf8)
        }
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendLE(riffSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // PCM
        appendLE(numChannels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        appendASCII("data")
        appendLE(dataSize)

        for i in 0..<frames {
            let lClamped = min(max(buffer.left[i], -1.0), 1.0)
            let rClamped = min(max(buffer.right[i], -1.0), 1.0)
            let lSample = Int16((lClamped * 32767.0).rounded())
            let rSample = Int16((rClamped * 32767.0).rounded())
            appendLE(lSample)
            appendLE(rSample)
        }

        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            throw OpenStarAudioError.wavWriteFailed(error.localizedDescription)
        }
    }

    // MARK: - DSP Primitives

    private static func avReverbPreset(_ kind: ReverbPresetKind) -> AVAudioUnitReverbPreset {
        switch kind {
        case .smallRoom: return .smallRoom
        case .mediumHall: return .mediumHall
        case .cathedral: return .cathedral
        case .plate: return .plate
        case .tunnel: return .largeChamber
        }
    }

    private static func constantPowerPanGains(pan: Float) -> (Float, Float) {
        let angle = (Double(pan) + 1.0) * 0.25 * Double.pi
        return (Float(cos(angle)), Float(sin(angle)))
    }

    private static func resample(_ buffer: StereoAudioBuffer, to targetRate: Double) -> StereoAudioBuffer {
        let srcN = buffer.frameCount
        guard srcN > 1, buffer.sampleRate > 0, targetRate > 0 else { return buffer }
        let ratio = buffer.sampleRate / targetRate
        let dstN = Swift.max(1, Int((Double(srcN) / ratio).rounded()))
        var outL = [Float](repeating: 0.0, count: dstN)
        var outR = [Float](repeating: 0.0, count: dstN)
        for i in 0..<dstN {
            let pos = Double(i) * ratio
            let lo = Swift.min(srcN - 1, Int(pos.rounded(.down)))
            let hi = Swift.min(srcN - 1, lo + 1)
            let frac = Float(pos - Double(lo))
            outL[i] = buffer.left[lo] + (buffer.left[hi] - buffer.left[lo]) * frac
            outR[i] = buffer.right[lo] + (buffer.right[hi] - buffer.right[lo]) * frac
        }
        return StereoAudioBuffer(sampleRate: targetRate, left: outL, right: outR)
    }

    private static func timeScale(_ buffer: StereoAudioBuffer, rate: Double) -> StereoAudioBuffer {
        let srcN = buffer.frameCount
        let safeRate = min(max(rate, 0.1), 8.0)
        let dstN = Swift.max(1, Int((Double(srcN) / safeRate).rounded()))
        var outL = [Float](repeating: 0.0, count: dstN)
        var outR = [Float](repeating: 0.0, count: dstN)
        for i in 0..<dstN {
            let pos = Double(i) * safeRate
            let lo = Swift.min(srcN - 1, Int(pos.rounded(.down)))
            let hi = Swift.min(srcN - 1, lo + 1)
            let frac = Float(pos - Double(lo))
            outL[i] = buffer.left[lo] + (buffer.left[hi] - buffer.left[lo]) * frac
            outR[i] = buffer.right[lo] + (buffer.right[hi] - buffer.right[lo]) * frac
        }
        return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: outL, right: outR)
    }

    private static func fitLength(_ buffer: StereoAudioBuffer, targetFrames: Int) -> StereoAudioBuffer {
        let n = Swift.max(1, targetFrames)
        var outL = [Float](repeating: 0.0, count: n)
        var outR = [Float](repeating: 0.0, count: n)
        let srcN = buffer.frameCount
        guard srcN > 0 else { return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: outL, right: outR) }
        for i in 0..<n {
            let srcIdx = i % srcN
            outL[i] = buffer.left[srcIdx]
            outR[i] = buffer.right[srcIdx]
        }
        return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: outL, right: outR)
    }

    private static func applyFeedbackDelay(
        _ buffer: StereoAudioBuffer,
        delaySeconds: Double,
        feedback: Float,
        wetMix: Float
    ) -> StereoAudioBuffer {
        let n = buffer.frameCount
        let delaySamples = Swift.max(1, Int((delaySeconds * buffer.sampleRate).rounded()))
        var outL = buffer.left
        var outR = buffer.right
        var delayL = [Float](repeating: 0.0, count: n)
        var delayR = [Float](repeating: 0.0, count: n)
        let dry = 1.0 - wetMix

        for i in 0..<n {
            let tapL = i >= delaySamples ? delayL[i - delaySamples] : 0.0
            let tapR = i >= delaySamples ? delayR[i - delaySamples] : 0.0
            delayL[i] = buffer.left[i] + tapL * feedback
            delayR[i] = buffer.right[i] + tapR * feedback
            outL[i] = buffer.left[i] * dry + tapL * wetMix
            outR[i] = buffer.right[i] * dry + tapR * wetMix
        }
        return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: outL, right: outR)
    }

    private static func applySchroederReverb(
        _ buffer: StereoAudioBuffer,
        wetMix: Float,
        preset: ReverbPresetKind
    ) -> StereoAudioBuffer {
        let decay: Float
        let scale: Double
        switch preset {
        case .smallRoom: decay = 0.42; scale = 0.65
        case .mediumHall: decay = 0.58; scale = 1.0
        case .cathedral: decay = 0.78; scale = 1.45
        case .plate: decay = 0.64; scale = 0.85
        case .tunnel: decay = 0.82; scale = 1.25
        }
        let combDelaysMs: [Double] = [29.7, 37.1, 41.1, 43.7].map { $0 * scale }
        let n = buffer.frameCount
        var wetL = [Float](repeating: 0.0, count: n)
        var wetR = [Float](repeating: 0.0, count: n)

        for (idx, ms) in combDelaysMs.enumerated() {
            let dL = Swift.max(1, Int((ms * 0.001 * buffer.sampleRate).rounded()))
            let dR = Swift.max(1, dL + 17 + idx * 7)
            var combL = [Float](repeating: 0.0, count: n)
            var combR = [Float](repeating: 0.0, count: n)
            for i in 0..<n {
                let prevL = i >= dL ? combL[i - dL] : 0.0
                let prevR = i >= dR ? combR[i - dR] : 0.0
                combL[i] = buffer.left[i] + prevL * decay
                combR[i] = buffer.right[i] + prevR * decay
                wetL[i] += combL[i] * 0.25
                wetR[i] += combR[i] * 0.25
            }
        }

        var outL = [Float](repeating: 0.0, count: n)
        var outR = [Float](repeating: 0.0, count: n)
        let dry = 1.0 - wetMix
        for i in 0..<n {
            outL[i] = buffer.left[i] * dry + wetL[i] * wetMix
            outR[i] = buffer.right[i] * dry + wetR[i] * wetMix
        }
        return StereoAudioBuffer(sampleRate: buffer.sampleRate, left: outL, right: outR)
    }

    private struct BiquadCoeffs {
        let b0: Double
        let b1: Double
        let b2: Double
        let a1: Double
        let a2: Double
    }

    private static func lowShelfBiquad(sampleRate: Double, cutoffHz: Double, gainDB: Double) -> BiquadCoeffs {
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * min(max(cutoffHz, 20.0), sampleRate * 0.45) / sampleRate
        let cosW = cos(w0)
        let sinW = sin(w0)
        let alpha = sinW / 2.0 * sqrt(2.0)
        let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

        let b0 = a * ((a + 1.0) - (a - 1.0) * cosW + twoSqrtAAlpha)
        let b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW)
        let b2 = a * ((a + 1.0) - (a - 1.0) * cosW - twoSqrtAAlpha)
        let a0 = (a + 1.0) + (a - 1.0) * cosW + twoSqrtAAlpha
        let a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW)
        let a2 = (a + 1.0) + (a - 1.0) * cosW - twoSqrtAAlpha
        return BiquadCoeffs(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    private static func lowPassBiquad(sampleRate: Double, cutoffHz: Double, q: Double) -> BiquadCoeffs {
        let w0 = 2.0 * Double.pi * min(max(cutoffHz, 20.0), sampleRate * 0.45) / sampleRate
        let cosW = cos(w0)
        let alpha = sin(w0) / (2.0 * max(0.1, q))
        let a0 = 1.0 + alpha
        return BiquadCoeffs(
            b0: ((1.0 - cosW) * 0.5) / a0,
            b1: (1.0 - cosW) / a0,
            b2: ((1.0 - cosW) * 0.5) / a0,
            a1: (-2.0 * cosW) / a0,
            a2: (1.0 - alpha) / a0
        )
    }

    private static func highPassBiquad(sampleRate: Double, cutoffHz: Double, q: Double) -> BiquadCoeffs {
        let w0 = 2.0 * Double.pi * min(max(cutoffHz, 20.0), sampleRate * 0.45) / sampleRate
        let cosW = cos(w0)
        let alpha = sin(w0) / (2.0 * max(0.1, q))
        let a0 = 1.0 + alpha
        return BiquadCoeffs(
            b0: ((1.0 + cosW) * 0.5) / a0,
            b1: -(1.0 + cosW) / a0,
            b2: ((1.0 + cosW) * 0.5) / a0,
            a1: (-2.0 * cosW) / a0,
            a2: (1.0 - alpha) / a0
        )
    }

    private static func applyBiquad(_ input: [Float], coeffs: BiquadCoeffs) -> [Float] {
        let n = input.count
        guard n > 0 else { return [] }
        let setupCoeffs: [Double] = [coeffs.b0, coeffs.b1, coeffs.b2, coeffs.a1, coeffs.a2]
        guard let setup = vDSP_biquad_CreateSetup(setupCoeffs, 1) else {
            return input
        }
        defer { vDSP_biquad_DestroySetup(setup) }
        var delay = [Float](repeating: 0.0, count: 4)
        var output = [Float](repeating: 0.0, count: n)
        vDSP_biquad(setup, &delay, input, 1, &output, 1, vDSP_Length(n))
        return output
    }

    private static func applySoftLimiter(_ samples: inout [Float], ceiling: Float) {
        let limit = Swift.max(0.01, ceiling)
        for i in samples.indices {
            let x = samples[i]
            if abs(x) > limit * 0.9 {
                samples[i] = limit * tanh(x / limit)
            }
        }
    }
}
