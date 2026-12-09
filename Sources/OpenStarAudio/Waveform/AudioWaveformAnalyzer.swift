import Accelerate
import AVFoundation
import Foundation
import OpenStarCore

/// Single quantized waveform bin for high-FPS timeline rendering.
public struct WaveformBin: Sendable, Codable, Equatable {
    public var peak: Float
    public var rms: Float

    public init(peak: Float, rms: Float) {
        self.peak = min(max(peak, 0.0), 1.0)
        self.rms = min(max(rms, 0.0), 1.0)
    }
}

/// Multi-resolution waveform LOD summary computed with `Accelerate/vDSP`.
public struct WaveformSummary: Sendable, Codable, Equatable {
    public var sampleRate: Double
    public var frameCount: Int
    public var durationSeconds: Double
    public var bins: [WaveformBin]
    public var peakAmplitude: Float

    public init(
        sampleRate: Double,
        frameCount: Int,
        durationSeconds: Double,
        bins: [WaveformBin],
        peakAmplitude: Float
    ) {
        self.sampleRate = sampleRate
        self.frameCount = frameCount
        self.durationSeconds = durationSeconds
        self.bins = bins
        self.peakAmplitude = peakAmplitude
    }
}

/// Result of spectral-flux transient detection and tempo estimation.
public struct BeatDetectionResult: Sendable, Equatable {
    public var markers: [BeatMarker]
    public var estimatedBPM: Double?

    public init(markers: [BeatMarker], estimatedBPM: Double?) {
        self.markers = markers
        self.estimatedBPM = estimatedBPM
    }
}

/// High-performance `Accelerate/vDSP` audio waveform extractor and beat transient detector.
public enum AudioWaveformAnalyzer {
    /// Decodes an audio file into mono Float32 samples alongside its native sample rate.
    public static func loadMonoPCM(from url: URL) throws -> (samples: [Float], sampleRate: Double) {
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw OpenStarAudioError.unreadableAudioFile(url.path)
        }

        let processingFormat = file.processingFormat
        let sampleRate = processingFormat.sampleRate
        guard sampleRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(sampleRate)
        }
        let totalFrames = Int(file.length)
        guard totalFrames > 0 else {
            throw OpenStarAudioError.emptyAudioSignal
        }

        let channelCount = Int(processingFormat.channelCount)
        let chunkFrames: AVAudioFrameCount = 32_768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: chunkFrames) else {
            throw OpenStarAudioError.unreadableAudioFile(url.path)
        }

        var mono: [Float] = []
        mono.reserveCapacity(totalFrames)

        while file.framePosition < file.length {
            buffer.frameLength = 0
            do {
                try file.read(into: buffer)
            } catch {
                throw OpenStarAudioError.unreadableAudioFile(url.path)
            }
            let readCount = Int(buffer.frameLength)
            if readCount == 0 { break }
            guard let floatData = buffer.floatChannelData else {
                throw OpenStarAudioError.unreadableAudioFile(url.path)
            }

            if channelCount <= 1 {
                let ptr = floatData[0]
                mono.append(contentsOf: UnsafeBufferPointer(start: ptr, count: readCount))
            } else {
                var mixed = [Float](repeating: 0.0, count: readCount)
                for ch in 0..<channelCount {
                    let src = UnsafeBufferPointer(start: floatData[ch], count: readCount)
                    for i in 0..<readCount {
                        mixed[i] += src[i]
                    }
                }
                let invChannels = 1.0 / Float(channelCount)
                mixed = vDSP.multiply(invChannels, mixed)
                mono.append(contentsOf: mixed)
            }
        }

        guard !mono.isEmpty else {
            throw OpenStarAudioError.emptyAudioSignal
        }
        return (mono, sampleRate)
    }

    /// Computes normalized Peak and RMS waveform bins using `vDSP_maxmgv` and `vDSP_rmsqv`.
    public static func analyzeWaveform(
        samples: [Float],
        sampleRate: Double,
        binCount: Int = 256,
        normalize: Bool = true
    ) throws -> WaveformSummary {
        guard sampleRate > 0 else {
            throw OpenStarAudioError.invalidSampleRate(sampleRate)
        }
        guard !samples.isEmpty else {
            throw OpenStarAudioError.emptyAudioSignal
        }

        let clampedBins = Swift.max(1, Swift.min(binCount, samples.count))
        var globalPeak: Float = 0.0
        samples.withUnsafeBufferPointer { buf in
            vDSP_maxmgv(buf.baseAddress!, 1, &globalPeak, vDSP_Length(samples.count))
        }
        let normFactor: Float = (normalize && globalPeak > 1e-6) ? (1.0 / globalPeak) : 1.0

        var bins: [WaveformBin] = []
        bins.reserveCapacity(clampedBins)

        let framesPerBin = Double(samples.count) / Double(clampedBins)
        samples.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            for i in 0..<clampedBins {
                let start = Int((Double(i) * framesPerBin).rounded(.down))
                let end = Swift.min(samples.count, Swift.max(start + 1, Int((Double(i + 1) * framesPerBin).rounded(.down))))
                let count = end - start
                var localPeak: Float = 0.0
                var localRMS: Float = 0.0
                vDSP_maxmgv(base.advanced(by: start), 1, &localPeak, vDSP_Length(count))
                vDSP_rmsqv(base.advanced(by: start), 1, &localRMS, vDSP_Length(count))
                bins.append(WaveformBin(peak: localPeak * normFactor, rms: localRMS * normFactor))
            }
        }

        return WaveformSummary(
            sampleRate: sampleRate,
            frameCount: samples.count,
            durationSeconds: Double(samples.count) / sampleRate,
            bins: bins,
            peakAmplitude: globalPeak
        )
    }

    /// Convenience wrapper loading an audio file and computing its waveform summary.
    public static func analyzeWaveform(
        url: URL,
        binCount: Int = 256,
        normalize: Bool = true
    ) throws -> WaveformSummary {
        let (samples, rate) = try loadMonoPCM(from: url)
        return try analyzeWaveform(samples: samples, sampleRate: rate, binCount: binCount, normalize: normalize)
    }

    /// Detects musical beat transients using `vDSP` windowed real-FFT spectral flux + adaptive
    /// local peak picking, returning sorted `BeatMarker`s and an estimated BPM.
    public static func detectBeatMarkers(
        samples: [Float],
        sampleRate: Double,
        fftSize: Int = 1024,
        hopSize: Int = 512,
        sensitivity: Double = 1.45,
        minSpacingSeconds: Double = 0.22
    ) throws -> BeatDetectionResult {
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

        var frame = [Float](repeating: 0.0, count: fftSize)
        var realp = [Float](repeating: 0.0, count: halfN)
        var imagp = [Float](repeating: 0.0, count: halfN)
        var powerMags = [Float](repeating: 0.0, count: halfN)
        var magnitudes = [Float](repeating: 0.0, count: halfN)
        var prevMagnitudes = [Float](repeating: 0.0, count: halfN)

        var fluxValues: [Float] = []
        var frameTimes: [Double] = []

        var offset = 0
        while offset + fftSize <= samples.count {
            samples.withUnsafeBufferPointer { sBuf in
                vDSP_vmul(sBuf.baseAddress!.advanced(by: offset), 1, window, 1, &frame, 1, vDSP_Length(fftSize))
            }

            realp.withUnsafeMutableBufferPointer { rBuf in
                imagp.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    frame.withUnsafeBytes { rawBytes in
                        let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                        vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(halfN))
                    }
                    vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &powerMags, 1, vDSP_Length(halfN))
                }
            }

            // Convert power to amplitude (sqrt) without overlapping inout access
            var count32 = Int32(halfN)
            vvsqrtf(&magnitudes, powerMags, &count32)

            // Half-wave rectified spectral flux (focusing on low-to-mid percussion bins up to ~4 kHz)
            let maxBin = Swift.min(halfN, Swift.max(4, Int((4000.0 / sampleRate) * Double(fftSize))))
            var flux: Float = 0.0
            for bin in 1..<maxBin {
                let diff = magnitudes[bin] - prevMagnitudes[bin]
                if diff > 0.0 {
                    flux += diff
                }
            }
            fluxValues.append(flux)
            frameTimes.append(Double(offset) / sampleRate)

            prevMagnitudes = magnitudes
            offset += safeHop
        }

        guard !fluxValues.isEmpty else {
            return BeatDetectionResult(markers: [], estimatedBPM: nil)
        }

        var maxFlux: Float = 0.0
        vDSP_maxv(fluxValues, 1, &maxFlux, vDSP_Length(fluxValues.count))
        guard maxFlux > 1e-5 else {
            return BeatDetectionResult(markers: [], estimatedBPM: nil)
        }

        let thresholdMultiplier = Float(Swift.max(1.05, sensitivity))
        let localRadius = 6
        var markers: [BeatMarker] = []
        var lastMarkerTime = -Double.greatestFiniteMagnitude
        var beatIndex = 1

        for i in 0..<fluxValues.count {
            let val = fluxValues[i]
            let prev = i > 0 ? fluxValues[i - 1] : 0.0
            let next = (i + 1) < fluxValues.count ? fluxValues[i + 1] : 0.0
            guard val >= prev && val >= next && val > maxFlux * 0.12 else { continue }

            let winStart = Swift.max(0, i - localRadius)
            let winEnd = Swift.min(fluxValues.count - 1, i + localRadius)
            var sum: Float = 0.0
            for k in winStart...winEnd { sum += fluxValues[k] }
            let localMean = sum / Float(winEnd - winStart + 1)

            let adaptiveThreshold = Swift.max(localMean * thresholdMultiplier, maxFlux * 0.18)
            let timeSec = frameTimes[i]
            if val >= adaptiveThreshold && (timeSec - lastMarkerTime) >= minSpacingSeconds {
                let normalizedStrength = Double(min(max(val / maxFlux, 0.0), 1.0))
                markers.append(BeatMarker(
                    time: MediaTime(seconds: timeSec),
                    label: "\(beatIndex)",
                    source: .transientAuto,
                    strength: normalizedStrength
                ))
                lastMarkerTime = timeSec
                beatIndex += 1
            }
        }

        let bpm = estimateBPM(from: markers)
        return BeatDetectionResult(markers: markers, estimatedBPM: bpm)
    }

    private static func estimateBPM(from markers: [BeatMarker]) -> Double? {
        guard markers.count >= 3 else { return nil }
        var intervals: [Double] = []
        intervals.reserveCapacity(markers.count - 1)
        for i in 1..<markers.count {
            let dt = markers[i].time.seconds - markers[i - 1].time.seconds
            if dt >= 0.25 && dt <= 2.0 {
                intervals.append(dt)
            }
        }
        guard !intervals.isEmpty else { return nil }
        intervals.sort()
        let medianInterval = intervals[intervals.count / 2]
        guard medianInterval > 0 else { return nil }
        var bpm = 60.0 / medianInterval
        while bpm < 60.0 { bpm *= 2.0 }
        while bpm > 200.0 { bpm *= 0.5 }
        return bpm
    }
}
