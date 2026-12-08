import Foundation
import OpenStarCore

/// Pure operations on keyframe tracks: magnetic beat snapping, frame-stepping,
/// timing scaling, reversal, clipboard copy/paste, and analytical velocity evaluation.
public enum KeyframeTrackOps {
    /// Snaps `time` to the nearest `BeatMarker` within `toleranceSeconds` (if any),
    /// quantized to `frameRate`.
    public static func snapTime(
        _ time: MediaTime,
        to beatMarkers: [BeatMarker],
        toleranceSeconds: Double = 0.06,
        frameRate: FrameRate = .fps30
    ) -> MediaTime {
        guard !beatMarkers.isEmpty, toleranceSeconds > 0.0 else {
            return quantize(time, to: frameRate)
        }
        var bestMarker: BeatMarker?
        var bestDistance = toleranceSeconds
        for marker in beatMarkers {
            let dist = abs(marker.time.seconds - time.seconds)
            if dist <= bestDistance {
                bestDistance = dist
                bestMarker = marker
            }
        }
        if let matched = bestMarker {
            return quantize(matched.time, to: frameRate)
        }
        return quantize(time, to: frameRate)
    }

    public static func stepFrame(
        from time: MediaTime,
        deltaFrames: Int64,
        frameRate: FrameRate,
        clampTo bounds: MediaTimeRange? = nil
    ) -> MediaTime {
        let stepped = time.stepping(frames: deltaFrames, at: frameRate)
        if let bounds {
            return stepped.clamped(to: bounds)
        }
        return stepped
    }

    public static func quantize(_ time: MediaTime, to frameRate: FrameRate) -> MediaTime {
        let index = Int64((time.seconds * frameRate.framesPerSecond).rounded())
        return MediaTime(frameIndex: index, frameRate: frameRate)
    }

    public static func shiftKeyframes<V: Sendable & Codable & Hashable>(
        in property: inout AnimatableProperty<V>,
        by delta: MediaTime
    ) {
        for idx in property.keyframes.indices {
            property.keyframes[idx].time = property.keyframes[idx].time + delta
        }
        property.keyframes.sort { $0.time < $1.time }
    }

    public static func scaleKeyframeTiming<V: Sendable & Codable & Hashable>(
        in property: inout AnimatableProperty<V>,
        oldDuration: MediaTime,
        newDuration: MediaTime
    ) {
        let oldSec = oldDuration.seconds
        guard oldSec > 1e-6 else { return }
        let ratio = max(0.0, newDuration.seconds) / oldSec
        for idx in property.keyframes.indices {
            let scaledSec = property.keyframes[idx].time.seconds * ratio
            property.keyframes[idx].time = MediaTime(seconds: scaledSec, timescale: property.keyframes[idx].time.timescale)
        }
        property.keyframes.sort { $0.time < $1.time }
    }

    /// Reverses keyframe order across `[0, clipDuration]` and mirrors segment outgoing curves
    /// so playback reversed along the track traces the exact symmetric motion curve.
    public static func reverseKeyframes<V: Sendable & Codable & Hashable>(
        in property: inout AnimatableProperty<V>,
        clipDuration: MediaTime
    ) {
        guard property.keyframes.count >= 2 else {
            if property.keyframes.count == 1 {
                property.keyframes[0].time = MediaTime.max(.zero, clipDuration - property.keyframes[0].time)
            }
            return
        }

        let sorted = property.keyframes.sorted { $0.time < $1.time }
        var reversed: [Keyframe<V>] = []
        reversed.reserveCapacity(sorted.count)

        for i in (0..<sorted.count).reversed() {
            let original = sorted[i]
            let mirroredTime = MediaTime.max(.zero, clipDuration - original.time)
            let outgoingEasing: EasingKind
            if i > 0 {
                outgoingEasing = sorted[i - 1].easingOut.mirrored()
            } else {
                outgoingEasing = .linear
            }
            reversed.append(
                Keyframe(
                    id: original.id,
                    time: mirroredTime,
                    value: original.value,
                    easingOut: outgoingEasing
                )
            )
        }
        property.keyframes = reversed.sorted { $0.time < $1.time }
    }

    public static func copyKeyframes<V: Sendable & Codable & Hashable>(
        from property: AnimatableProperty<V>,
        in range: MediaTimeRange? = nil
    ) -> [Keyframe<V>] {
        let matched: [Keyframe<V>]
        if let range {
            matched = property.keyframes.filter { range.contains($0.time) }
        } else {
            matched = property.keyframes
        }
        guard let anchor = matched.first?.time else { return [] }
        return matched.map { kf in
            Keyframe(
                id: KeyframeID(),
                time: kf.time - anchor,
                value: kf.value,
                easingOut: kf.easingOut
            )
        }
    }

    public static func pasteKeyframes<V: Sendable & Codable & Hashable>(
        _ copied: [Keyframe<V>],
        into property: inout AnimatableProperty<V>,
        at offset: MediaTime
    ) {
        for kf in copied {
            let inserted = Keyframe(
                id: KeyframeID(),
                time: kf.time + offset,
                value: kf.value,
                easingOut: kf.easingOut
            )
            property.upsertKeyframe(inserted)
        }
    }

    public static func evaluateTrack(
        _ property: AnimatableProperty<Double>,
        at time: MediaTime,
        evaluator: PrecisionEasingEvaluator = PrecisionEasingEvaluator()
    ) -> (value: Double, velocityPerSecond: Double) {
        let kfs = property.keyframes
        guard let first = kfs.first else {
            return (property.baseValue, 0.0)
        }
        if time <= first.time || kfs.count == 1 {
            return (first.value, 0.0)
        }
        guard let last = kfs.last, time < last.time else {
            return (kfs[kfs.count - 1].value, 0.0)
        }

        for idx in 0..<(kfs.count - 1) {
            let k0 = kfs[idx]
            let k1 = kfs[idx + 1]
            if time >= k0.time && time <= k1.time {
                let span = (k1.time - k0.time).seconds
                guard span > 1e-9 else { return (k1.value, 0.0) }
                let normT = (time - k0.time).seconds / span
                let (easedY, curveSlope) = evaluator.evaluateWithSpeed(easing: k0.easingOut, t: normT)
                let deltaV = k1.value - k0.value
                return (k0.value + deltaV * easedY, (deltaV / span) * curveSlope)
            }
        }
        return (last.value, 0.0)
    }
}
