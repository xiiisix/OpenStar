import Foundation
import OpenStarCore

public struct RemappedFrameSample: Sendable, Hashable {
    public var timelineTime: MediaTime
    public var sourceTime: MediaTime
    public var previousFrameTime: MediaTime
    public var nextFrameTime: MediaTime
    public var blendFraction: Float
    public var instantaneousSpeed: Double
    public var isFrozen: Bool
    public var isReversed: Bool
    public var recommendedMode: FrameInterpolationMode

    public init(
        timelineTime: MediaTime,
        sourceTime: MediaTime,
        previousFrameTime: MediaTime,
        nextFrameTime: MediaTime,
        blendFraction: Float,
        instantaneousSpeed: Double,
        isFrozen: Bool,
        isReversed: Bool,
        recommendedMode: FrameInterpolationMode
    ) {
        self.timelineTime = timelineTime
        self.sourceTime = sourceTime
        self.previousFrameTime = previousFrameTime
        self.nextFrameTime = nextFrameTime
        self.blendFraction = blendFraction
        self.instantaneousSpeed = instantaneousSpeed
        self.isFrozen = isFrozen
        self.isReversed = isReversed
        self.recommendedMode = recommendedMode
    }
}

public struct AudioTimeRemapSegment: Sendable, Hashable {
    public var timelineRange: MediaTimeRange
    public var sourceRange: MediaTimeRange
    public var effectiveRate: Double
    public var isReversed: Bool
    public var isSilent: Bool

    public init(
        timelineRange: MediaTimeRange,
        sourceRange: MediaTimeRange,
        effectiveRate: Double,
        isReversed: Bool,
        isSilent: Bool
    ) {
        self.timelineRange = timelineRange
        self.sourceRange = sourceRange
        self.effectiveRate = effectiveRate
        self.isReversed = isReversed
        self.isSilent = isSilent
    }
}

/// High-precision Gauss-Legendre velocity curve integrator mapping clip-local timeline time
/// to source media time across `0.0x–8.0x` speed ramps, forward/reverse/ping-pong directions,
/// and inserted hold freeze frames.
public struct VelocityTimeMapper: Sendable {
    public let sourceRange: MediaTimeRange
    public let directionMode: PlaybackDirectionMode
    public let pingPongLoops: Int
    public let velocityCurve: VelocityCurve
    public let freezeFrame: FreezeFrameSpec?
    public let sourceFrameRate: FrameRate

    public let resolvedTimelineDuration: MediaTime
    public let activeTimelineDurationSeconds: Double
    public let freezeTriggerTimelineSeconds: Double

    private let stepSeconds: Double
    private let cumulativeTravelLUT: [Double]
    private let targetSourceTravelSeconds: Double

    public init(
        clip: TimelineClip,
        sourceFrameRate: FrameRate = .fps30,
        samplesPerSecond: Int = 240,
        evaluator: PrecisionEasingEvaluator = PrecisionEasingEvaluator()
    ) {
        self.init(
            sourceRange: clip.sourceRange,
            velocityCurve: clip.velocityCurve,
            directionMode: clip.directionMode,
            pingPongLoops: clip.pingPongLoops,
            freezeFrame: clip.freezeFrame,
            sourceFrameRate: sourceFrameRate,
            samplesPerSecond: samplesPerSecond,
            evaluator: evaluator
        )
    }

    public init(
        sourceRange: MediaTimeRange,
        velocityCurve: VelocityCurve = .identity,
        directionMode: PlaybackDirectionMode = .forward,
        pingPongLoops: Int = 1,
        freezeFrame: FreezeFrameSpec? = nil,
        sourceFrameRate: FrameRate = .fps30,
        samplesPerSecond: Int = 240,
        evaluator: PrecisionEasingEvaluator = PrecisionEasingEvaluator()
    ) {
        self.sourceRange = sourceRange
        self.velocityCurve = velocityCurve
        self.directionMode = directionMode
        self.pingPongLoops = max(1, pingPongLoops)
        self.freezeFrame = freezeFrame
        self.sourceFrameRate = sourceFrameRate

        let srcDur = max(0.0, sourceRange.duration.seconds)
        let targetTravel: Double = switch directionMode {
        case .forward, .reverse:
            srcDur
        case .pingPong:
            srcDur * Double(2 * self.pingPongLoops)
        }
        self.targetSourceTravelSeconds = targetTravel

        let dt = 1.0 / Double(max(60, samplesPerSecond))
        self.stepSeconds = dt

        if targetTravel <= 1e-6 {
            self.cumulativeTravelLUT = [0.0]
            self.activeTimelineDurationSeconds = 0.0
            self.freezeTriggerTimelineSeconds = 0.0
            let holdSec = freezeFrame?.holdDuration.seconds ?? 0.0
            self.resolvedTimelineDuration = MediaTime(seconds: holdSec)
            return
        }

        // Fast exact analytic LUT when velocity curve is inactive or effectively constant 1x
        let points = velocityCurve.points
        if !velocityCurve.isEnabled || points.isEmpty {
            let stepCount = max(1, Int(ceil(targetTravel / dt)))
            var lut = [Double]()
            lut.reserveCapacity(stepCount + 1)
            for idx in 0..<stepCount {
                lut.append(Double(idx) * dt)
            }
            lut.append(targetTravel)
            self.cumulativeTravelLUT = lut
            self.activeTimelineDurationSeconds = targetTravel
        } else {
            let lastPointTime = points.last?.time.seconds ?? 0.0
            let tailSpeed = points.last?.speedMultiplier ?? 1.0
            let maxHorizon: Double
            if tailSpeed > 1e-4 {
                maxHorizon = max(lastPointTime + (targetTravel / max(0.05, tailSpeed)) + 2.0, targetTravel * 40.0)
            } else {
                // Tail speed is 0.0x (freeze tail): cap integration right after last point
                maxHorizon = max(lastPointTime, min(targetTravel, 1.0))
            }

            var lut: [Double] = [0.0]
            var t = 0.0
            var traveled = 0.0
            var activeDur = 0.0
            var reachedTarget = false

            while t < maxHorizon && lut.count < 2_000_000 {
                let nextT = min(maxHorizon, t + dt)
                let delta = Self.integrateSpeedGL4(
                    from: t,
                    to: nextT,
                    points: points,
                    evaluator: evaluator
                )
                if traveled + delta >= targetTravel {
                    let remain = max(0.0, targetTravel - traveled)
                    let spanT = nextT - t
                    let frac = delta > 1e-12 ? min(max(remain / delta, 0.0), 1.0) : 1.0
                    activeDur = t + spanT * frac
                    lut.append(targetTravel)
                    reachedTarget = true
                    break
                }
                traveled += delta
                lut.append(traveled)
                t = nextT
            }

            if !reachedTarget {
                activeDur = t
            }
            self.cumulativeTravelLUT = lut
            self.activeTimelineDurationSeconds = activeDur
        }

        // Resolve timeline timestamp where optional FreezeFrameSpec hold triggers
        if let freeze = freezeFrame, freeze.holdDuration > .zero {
            let clampedHoldSource = freeze.holdSourceTime.clamped(to: sourceRange)
            let rawOffset = max(0.0, (clampedHoldSource - sourceRange.start).seconds)
            let triggerTravel: Double = switch directionMode {
            case .forward, .pingPong:
                min(rawOffset, srcDur)
            case .reverse:
                max(0.0, srcDur - min(rawOffset, srcDur))
            }
            self.freezeTriggerTimelineSeconds = Self.timelineSeconds(
                forCumulativeTravel: triggerTravel,
                lut: self.cumulativeTravelLUT,
                stepSeconds: dt,
                activeDuration: self.activeTimelineDurationSeconds
            )
            self.resolvedTimelineDuration = MediaTime(
                seconds: self.activeTimelineDurationSeconds + freeze.holdDuration.seconds
            )
        } else {
            self.freezeTriggerTimelineSeconds = 0.0
            self.resolvedTimelineDuration = MediaTime(seconds: self.activeTimelineDurationSeconds)
        }
    }

    public func instantaneousSpeed(atTimelineSeconds timelineSeconds: Double) -> Double {
        let clamped = min(max(timelineSeconds, 0.0), resolvedTimelineDuration.seconds)
        if let freeze = freezeFrame, freeze.holdDuration > .zero {
            let holdDur = freeze.holdDuration.seconds
            if clamped >= freezeTriggerTimelineSeconds && clamped <= freezeTriggerTimelineSeconds + holdDur {
                return 0.0
            }
            let activeT = clamped > freezeTriggerTimelineSeconds + holdDur ? clamped - holdDur : clamped
            return activeInstantaneousSpeed(atActiveSeconds: activeT)
        }
        return activeInstantaneousSpeed(atActiveSeconds: clamped)
    }

    public func sample(atTimelineTime timelineTime: MediaTime) -> RemappedFrameSample {
        let clampedTime = MediaTime.max(.zero, MediaTime.min(timelineTime, resolvedTimelineDuration))
        let totalSec = clampedTime.seconds

        if let freeze = freezeFrame, freeze.holdDuration > .zero {
            let holdDur = freeze.holdDuration.seconds
            if totalSec >= freezeTriggerTimelineSeconds && totalSec <= freezeTriggerTimelineSeconds + holdDur {
                let holdSource = freeze.holdSourceTime.clamped(to: sourceRange)
                let frameIdx = holdSource.frameIndex(at: sourceFrameRate)
                let frameTime = MediaTime(frameIndex: frameIdx, frameRate: sourceFrameRate).clamped(to: sourceRange)
                return RemappedFrameSample(
                    timelineTime: clampedTime,
                    sourceTime: holdSource,
                    previousFrameTime: frameTime,
                    nextFrameTime: frameTime,
                    blendFraction: 0.0,
                    instantaneousSpeed: 0.0,
                    isFrozen: true,
                    isReversed: directionMode == .reverse,
                    recommendedMode: .nearest
                )
            }
        }

        let activeSeconds: Double
        if let freeze = freezeFrame, freeze.holdDuration > .zero, totalSec > freezeTriggerTimelineSeconds + freeze.holdDuration.seconds {
            activeSeconds = min(activeTimelineDurationSeconds, max(0.0, totalSec - freeze.holdDuration.seconds))
        } else {
            activeSeconds = min(activeTimelineDurationSeconds, max(0.0, totalSec))
        }

        let speed = activeInstantaneousSpeed(atActiveSeconds: activeSeconds)
        let traveled = cumulativeTravel(atActiveSeconds: activeSeconds)
        let (sourceOffset, isReversed) = foldedSourceOffset(forTraveledSeconds: traveled)
        let absSourceSec = sourceRange.start.seconds + sourceOffset
        let resolvedSourceTime = MediaTime(seconds: absSourceSec, timescale: sourceRange.start.timescale)
            .clamped(to: sourceRange)

        let fps = sourceFrameRate.framesPerSecond
        let exactFrame = absSourceSec * fps
        let frame0Idx = Int64(floor(exactFrame + 1e-9))
        let startFrameIdx = sourceRange.start.frameIndex(at: sourceFrameRate)
        let endFrameIdx = max(startFrameIdx, Int64(floor(sourceRange.end.seconds * fps + 1e-9)))
        let clampedF0 = min(max(frame0Idx, startFrameIdx), endFrameIdx)
        let clampedF1 = min(clampedF0 + 1, endFrameIdx)

        let frac = Float(min(max(exactFrame - Double(clampedF0), 0.0), 1.0))
        let prevTime = MediaTime(frameIndex: clampedF0, frameRate: sourceFrameRate).clamped(to: sourceRange)
        let nextTime = MediaTime(frameIndex: clampedF1, frameRate: sourceFrameRate).clamped(to: sourceRange)

        let isFrozen = speed < 0.05 || !velocityCurve.isEnabled && sourceRange.duration <= .zero
        let recommended: FrameInterpolationMode
        if isFrozen || clampedF0 == clampedF1 || frac < 0.01 || frac > 0.99 {
            recommended = .nearest
        } else {
            recommended = velocityCurve.interpolation
        }

        return RemappedFrameSample(
            timelineTime: clampedTime,
            sourceTime: resolvedSourceTime,
            previousFrameTime: prevTime,
            nextFrameTime: nextTime,
            blendFraction: frac,
            instantaneousSpeed: speed,
            isFrozen: isFrozen,
            isReversed: isReversed,
            recommendedMode: recommended
        )
    }

    /// Generates piecewise audio time-remap descriptors marking freeze sections (`effectiveRate < 0.05`)
    /// as silent (`isSilent = true`) to prevent `AVAudioEngine` buffer underruns or pitch glitches.
    public func buildAudioRemapSegments(segmentStepSeconds: Double = 0.05) -> [AudioTimeRemapSegment] {
        let total = resolvedTimelineDuration.seconds
        guard total > 1e-6 else { return [] }

        let step = max(0.01, segmentStepSeconds)
        let count = max(1, Int(ceil(total / step)))
        var segments: [AudioTimeRemapSegment] = []
        segments.reserveCapacity(count)

        for idx in 0..<count {
            let t0 = Double(idx) * (total / Double(count))
            let t1 = Double(idx + 1) * (total / Double(count))
            let s0 = sample(atTimelineTime: MediaTime(seconds: t0))
            let s1 = sample(atTimelineTime: MediaTime(seconds: t1))
            let midSpeed = instantaneousSpeed(atTimelineSeconds: 0.5 * (t0 + t1))

            let timelineRange = MediaTimeRange(
                start: MediaTime(seconds: t0),
                end: MediaTime(seconds: t1)
            )
            let minSrc = MediaTime.min(s0.sourceTime, s1.sourceTime)
            let maxSrc = MediaTime.max(s0.sourceTime, s1.sourceTime)
            let srcRange = MediaTimeRange(start: minSrc, end: maxSrc)
            let isFrozenHere = s0.isFrozen && s1.isFrozen
            let isSilent = isFrozenHere || midSpeed < 0.05 || s0.isReversed != s1.isReversed

            segments.append(
                AudioTimeRemapSegment(
                    timelineRange: timelineRange,
                    sourceRange: srcRange,
                    effectiveRate: isSilent ? 0.0 : midSpeed,
                    isReversed: s0.isReversed,
                    isSilent: isSilent
                )
            )
        }
        return segments
    }

    // MARK: - Private Integration & Folding Helpers

    private func activeInstantaneousSpeed(atActiveSeconds activeSeconds: Double) -> Double {
        Self.evaluateSpeed(
            at: activeSeconds,
            points: velocityCurve.isEnabled ? velocityCurve.points : [],
            evaluator: PrecisionEasingEvaluator()
        )
    }

    private func cumulativeTravel(atActiveSeconds activeSeconds: Double) -> Double {
        let count = cumulativeTravelLUT.count
        guard count > 1 else { return 0.0 }
        let clamped = min(max(activeSeconds, 0.0), activeTimelineDurationSeconds)
        if clamped >= activeTimelineDurationSeconds - 1e-12 {
            return targetSourceTravelSeconds
        }
        let fIndex = clamped / stepSeconds
        let lowIdx = min(max(0, Int(floor(fIndex))), count - 2)
        let frac = min(max(fIndex - Double(lowIdx), 0.0), 1.0)
        return cumulativeTravelLUT[lowIdx] + (cumulativeTravelLUT[lowIdx + 1] - cumulativeTravelLUT[lowIdx]) * frac
    }

    private func foldedSourceOffset(forTraveledSeconds traveled: Double) -> (offset: Double, isReversed: Bool) {
        let srcDur = max(0.0, sourceRange.duration.seconds)
        guard srcDur > 0.0 else { return (0.0, directionMode == .reverse) }

        switch directionMode {
        case .forward:
            return (min(max(traveled, 0.0), srcDur), false)
        case .reverse:
            return (max(0.0, srcDur - min(max(traveled, 0.0), srcDur)), true)
        case .pingPong:
            if traveled >= targetSourceTravelSeconds - 1e-9 {
                return (0.0, true)
            }
            let period = 2.0 * srcDur
            let mod = traveled.truncatingRemainder(dividingBy: period)
            if mod <= srcDur {
                return (mod, false)
            } else {
                return (max(0.0, period - mod), true)
            }
        }
    }

    private static func evaluateSpeed(
        at t: Double,
        points: [VelocityControlPoint],
        evaluator: PrecisionEasingEvaluator
    ) -> Double {
        guard let first = points.first else { return 1.0 }
        if t <= first.time.seconds || points.count == 1 {
            return min(max(first.speedMultiplier, VelocityControlPoint.minSpeed), VelocityControlPoint.maxSpeed)
        }
        if let last = points.last, t >= last.time.seconds {
            return min(max(last.speedMultiplier, VelocityControlPoint.minSpeed), VelocityControlPoint.maxSpeed)
        }
        for idx in 0..<(points.count - 1) {
            let p0 = points[idx]
            let p1 = points[idx + 1]
            let t0 = p0.time.seconds
            let t1 = p1.time.seconds
            if t >= t0 && t <= t1 {
                let span = t1 - t0
                guard span > 1e-9 else { return p1.speedMultiplier }
                let u = evaluator.evaluate(easing: p0.easingOut, t: (t - t0) / span)
                let rawSpeed = p0.speedMultiplier + (p1.speedMultiplier - p0.speedMultiplier) * u
                return min(max(rawSpeed, VelocityControlPoint.minSpeed), VelocityControlPoint.maxSpeed)
            }
        }
        return first.speedMultiplier
    }

    /// 4-point Gauss-Legendre numerical quadrature on `[a, b]`.
    private static func integrateSpeedGL4(
        from a: Double,
        to b: Double,
        points: [VelocityControlPoint],
        evaluator: PrecisionEasingEvaluator
    ) -> Double {
        let half = 0.5 * (b - a)
        let mid = 0.5 * (a + b)
        let nodes = [-0.8611363115940526, -0.3399810435848563, 0.3399810435848563, 0.8611363115940526]
        let weights = [0.3478548451374538, 0.6521451548625461, 0.6521451548625461, 0.3478548451374538]

        var sum = 0.0
        for i in 0..<4 {
            sum += weights[i] * evaluateSpeed(at: mid + half * nodes[i], points: points, evaluator: evaluator)
        }
        return max(0.0, half * sum)
    }

    private static func timelineSeconds(
        forCumulativeTravel target: Double,
        lut: [Double],
        stepSeconds: Double,
        activeDuration: Double
    ) -> Double {
        guard lut.count >= 2 else { return 0.0 }
        if target <= lut[0] { return 0.0 }
        if target >= lut[lut.count - 1] { return activeDuration }

        var lo = 0
        var hi = lut.count - 1
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if lut[mid] < target {
                lo = mid
            } else {
                hi = mid
            }
        }
        let v0 = lut[lo]
        let v1 = lut[hi]
        let t0 = Double(lo) * stepSeconds
        let t1 = min(activeDuration, Double(hi) * stepSeconds)
        let dv = v1 - v0
        guard dv > 1e-12 else { return t0 }
        let frac = min(max((target - v0) / dv, 0.0), 1.0)
        return t0 + (t1 - t0) * frac
    }
}
