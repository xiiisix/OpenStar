import Foundation
import OpenStarCore

/// Signature Video Star / AMV beat-synced velocity speed-ramp archetypes.
public enum VelocityEditStyle: String, Sendable, Codable, Hashable, CaseIterable {
    case velocityPump
    case slowMoDrop
    case hardBeatSnap
    case buildUpTurbo
    case smoothFlow

    public var displayName: String {
        switch self {
        case .velocityPump: return "Velocity Pump"
        case .slowMoDrop: return "Slow-Mo Beat Drop"
        case .hardBeatSnap: return "Hard Beat Snap"
        case .buildUpTurbo: return "Turbo Build-Up"
        case .smoothFlow: return "Smooth Flow"
        }
    }
}

/// Automated beat-synced keyframe & shader choreography styles for Multi-Layer edits.
public enum BeatChoreographyStyle: String, Sendable, Codable, Hashable, CaseIterable {
    case zoomPump
    case cameraShakeDrop
    case flashAndRGBHit
    case tiltBounce
    case amvFullCombo

    public var displayName: String {
        switch self {
        case .zoomPump: return "Zoom Pump"
        case .cameraShakeDrop: return "Camera Shake Drop"
        case .flashAndRGBHit: return "Flash + RGB Split"
        case .tiltBounce: return "Tilt Bounce"
        case .amvFullCombo: return "AMV Full Combo"
        }
    }
}

/// Pure, deterministic beat-synced choreography engine generating Video Star / AMV
/// velocity curves, beat-locked scale/rotation/shake/flash keyframes, and multi-clip
/// beat-synced montage timelines from `BeatMarker`s.
public enum BeatAutoEditEngine {
    /// Generates a beat-synchronized `VelocityCurve` aligned to `beatMarkers` inside `[0, clipDuration]`.
    public static func generateVelocityCurve(
        beatMarkers: [BeatMarker],
        clipDuration: MediaTime,
        style: VelocityEditStyle = .velocityPump,
        interpolation: FrameInterpolationMode = .opticalFlow,
        minBeatStrength: Double = 0.25
    ) -> VelocityCurve {
        let totalSec = Swift.max(0.05, clipDuration.seconds)
        let filteredBeats = beatMarkers
            .filter { $0.strength >= minBeatStrength && $0.time > .zero && $0.time < clipDuration }
            .sorted { $0.time < $1.time }

        guard !filteredBeats.isEmpty else {
            return VelocityCurve(
                isEnabled: true,
                interpolation: interpolation,
                points: [
                    VelocityControlPoint(time: .zero, speedMultiplier: 1.0, easingOut: .cubicBezier(.easeInOut)),
                    VelocityControlPoint(time: clipDuration, speedMultiplier: 1.0, easingOut: .linear)
                ]
            )
        }

        let snapCurve = CubicBezierCurve(x1: 0.12, y1: 0.92, x2: 0.25, y2: 1.0)
        let rampInCurve = CubicBezierCurve(x1: 0.72, y1: 0.0, x2: 0.92, y2: 0.35)

        var points: [VelocityControlPoint] = []
        points.append(VelocityControlPoint(time: .zero, speedMultiplier: 1.0, easingOut: .cubicBezier(rampInCurve)))

        for (index, beat) in filteredBeats.enumerated() {
            let tBeat = beat.time.seconds
            let prevSec = index > 0 ? filteredBeats[index - 1].time.seconds : 0.0
            let nextSec = (index + 1 < filteredBeats.count) ? filteredBeats[index + 1].time.seconds : totalSec
            let leadSpan = Swift.min(0.10, (tBeat - prevSec) * 0.35)
            let tailSpan = Swift.min(0.18, (nextSec - tBeat) * 0.45)

            switch style {
            case .velocityPump:
                if leadSpan > 0.02 {
                    points.append(VelocityControlPoint(
                        time: MediaTime(seconds: tBeat - leadSpan),
                        speedMultiplier: 3.4,
                        easingOut: .cubicBezier(snapCurve)
                    ))
                }
                points.append(VelocityControlPoint(
                    time: beat.time,
                    speedMultiplier: 0.35,
                    easingOut: .cubicBezier(.easeOut)
                ))
                if tailSpan > 0.03 {
                    points.append(VelocityControlPoint(
                        time: MediaTime(seconds: tBeat + tailSpan),
                        speedMultiplier: 1.15,
                        easingOut: .cubicBezier(rampInCurve)
                    ))
                }

            case .slowMoDrop:
                if leadSpan > 0.02 {
                    points.append(VelocityControlPoint(
                        time: MediaTime(seconds: tBeat - leadSpan),
                        speedMultiplier: 2.2,
                        easingOut: .cubicBezier(snapCurve)
                    ))
                }
                points.append(VelocityControlPoint(
                    time: beat.time,
                    speedMultiplier: 0.22,
                    easingOut: .cubicBezier(.easeInOut)
                ))
                if tailSpan > 0.03 {
                    points.append(VelocityControlPoint(
                        time: MediaTime(seconds: tBeat + tailSpan),
                        speedMultiplier: 0.65,
                        easingOut: .cubicBezier(rampInCurve)
                    ))
                }

            case .hardBeatSnap:
                if leadSpan > 0.015 {
                    points.append(VelocityControlPoint(
                        time: MediaTime(seconds: tBeat - leadSpan),
                        speedMultiplier: 5.0,
                        easingOut: .cubicBezier(snapCurve)
                    ))
                }
                points.append(VelocityControlPoint(
                    time: beat.time,
                    speedMultiplier: 0.18,
                    easingOut: .cubicBezier(.easeOut)
                ))

            case .buildUpTurbo:
                let progress = tBeat / totalSec
                let turboSpeed = 1.5 + progress * 4.5
                points.append(VelocityControlPoint(
                    time: beat.time,
                    speedMultiplier: turboSpeed,
                    easingOut: .cubicBezier(.easeIn)
                ))

            case .smoothFlow:
                let speed = (index % 2 == 0) ? 0.55 : 1.75
                points.append(VelocityControlPoint(
                    time: beat.time,
                    speedMultiplier: speed,
                    easingOut: .cubicBezier(.easeInOut)
                ))
            }
        }

        points.append(VelocityControlPoint(time: clipDuration, speedMultiplier: 1.0, easingOut: .linear))
        return VelocityCurve(isEnabled: true, interpolation: interpolation, points: points)
    }

    /// Keyframes a layer's `Transform3D` and/or GPU shaders (`cameraShake`, `beatFlashStrobe`,
    /// `rgbSplitChromatic`) directly onto every selected `BeatMarker` inside the layer's range.
    @discardableResult
    public static func applyBeatChoreography(
        to layer: inout Layer,
        beatMarkers: [BeatMarker],
        style: BeatChoreographyStyle = .amvFullCombo,
        intensity: Double = 1.0,
        minStrength: Double = 0.2,
        beatStride: Int = 1
    ) -> Int {
        let clampedIntensity = Swift.min(Swift.max(intensity, 0.1), 2.0)
        let stride = Swift.max(1, beatStride)
        let sorted = beatMarkers
            .filter { $0.strength >= minStrength && layer.timeRange.contains($0.time) }
            .sorted { $0.time < $1.time }

        let activeBeats = sorted.enumerated().compactMap { idx, marker in
            (idx % stride == 0) ? marker : nil
        }
        guard !activeBeats.isEmpty else { return 0 }

        let punchEasing = EasingKind.cubicBezier(CubicBezierCurve(x1: 0.08, y1: 0.96, x2: 0.24, y2: 1.0))
        let settleEasing = EasingKind.cubicBezier(.easeOut)

        let baseScaleX = layer.transform.scaleX.baseValue
        let baseScaleY = layer.transform.scaleY.baseValue
        let baseRotZ = layer.transform.rotationZ.baseValue

        var flashMixKfs: [Keyframe<Double>] = [Keyframe(time: .zero, value: 0.0, easingOut: .linear)]
        var shakeMixKfs: [Keyframe<Double>] = [Keyframe(time: .zero, value: 0.0, easingOut: .linear)]
        var rgbMixKfs: [Keyframe<Double>] = [Keyframe(time: .zero, value: 0.0, easingOut: .linear)]

        for (idx, beat) in activeBeats.enumerated() {
            let t = beat.time.seconds
            let strength = Swift.max(0.4, beat.strength) * clampedIntensity
            let preTime = MediaTime(seconds: Swift.max(0.0, t - 0.045))
            let hitTime = beat.time
            let decayTime = MediaTime(seconds: Swift.min(layer.timeRange.end.seconds, t + 0.19))

            switch style {
            case .zoomPump, .amvFullCombo:
                let boost = 1.0 + 0.18 * strength
                layer.transform.scaleX.upsertKeyframe(Keyframe(time: preTime, value: baseScaleX, easingOut: punchEasing))
                layer.transform.scaleY.upsertKeyframe(Keyframe(time: preTime, value: baseScaleY, easingOut: punchEasing))
                layer.transform.scaleX.upsertKeyframe(Keyframe(time: hitTime, value: baseScaleX * boost, easingOut: settleEasing))
                layer.transform.scaleY.upsertKeyframe(Keyframe(time: hitTime, value: baseScaleY * boost, easingOut: settleEasing))
                layer.transform.scaleX.upsertKeyframe(Keyframe(time: decayTime, value: baseScaleX, easingOut: .linear))
                layer.transform.scaleY.upsertKeyframe(Keyframe(time: decayTime, value: baseScaleY, easingOut: .linear))

            case .tiltBounce:
                let sign = (idx % 2 == 0) ? 1.0 : -1.0
                let tiltDeg = sign * 5.5 * strength
                let boost = 1.0 + 0.12 * strength
                layer.transform.rotationZ.upsertKeyframe(Keyframe(time: preTime, value: baseRotZ, easingOut: punchEasing))
                layer.transform.rotationZ.upsertKeyframe(Keyframe(time: hitTime, value: baseRotZ + tiltDeg, easingOut: settleEasing))
                layer.transform.rotationZ.upsertKeyframe(Keyframe(time: decayTime, value: baseRotZ, easingOut: .linear))
                layer.transform.scaleX.upsertKeyframe(Keyframe(time: hitTime, value: baseScaleX * boost, easingOut: settleEasing))
                layer.transform.scaleY.upsertKeyframe(Keyframe(time: hitTime, value: baseScaleY * boost, easingOut: settleEasing))
                layer.transform.scaleX.upsertKeyframe(Keyframe(time: decayTime, value: baseScaleX, easingOut: .linear))
                layer.transform.scaleY.upsertKeyframe(Keyframe(time: decayTime, value: baseScaleY, easingOut: .linear))

            case .cameraShakeDrop, .flashAndRGBHit:
                break
            }

            if style == .cameraShakeDrop || style == .amvFullCombo {
                shakeMixKfs.append(Keyframe(time: preTime, value: 0.0, easingOut: punchEasing))
                shakeMixKfs.append(Keyframe(time: hitTime, value: Swift.min(1.0, 0.85 * strength), easingOut: settleEasing))
                shakeMixKfs.append(Keyframe(time: decayTime, value: 0.0, easingOut: .linear))
            }

            if style == .flashAndRGBHit || style == .amvFullCombo {
                flashMixKfs.append(Keyframe(time: preTime, value: 0.0, easingOut: punchEasing))
                flashMixKfs.append(Keyframe(time: hitTime, value: Swift.min(1.0, 0.72 * strength), easingOut: settleEasing))
                flashMixKfs.append(Keyframe(time: decayTime, value: 0.0, easingOut: .linear))

                rgbMixKfs.append(Keyframe(time: preTime, value: 0.0, easingOut: punchEasing))
                rgbMixKfs.append(Keyframe(time: hitTime, value: Swift.min(1.0, 0.90 * strength), easingOut: settleEasing))
                rgbMixKfs.append(Keyframe(time: decayTime, value: 0.0, easingOut: .linear))
            }
        }

        if style == .cameraShakeDrop || style == .amvFullCombo {
            var shake = EffectCatalog.makeInstance(of: .cameraShake)
            shake.mix = AnimatableProperty(baseValue: 0.0, keyframes: shakeMixKfs)
            layer.effects.append(shake)
        }
        if style == .flashAndRGBHit || style == .amvFullCombo {
            var flash = EffectCatalog.makeInstance(of: .beatFlashStrobe)
            flash.mix = AnimatableProperty(baseValue: 0.0, keyframes: flashMixKfs)
            layer.effects.append(flash)

            var rgb = EffectCatalog.makeInstance(of: .rgbSplitChromatic)
            rgb.mix = AnimatableProperty(baseValue: 0.0, keyframes: rgbMixKfs)
            layer.effects.append(rgb)
        }

        return activeBeats.count
    }

    /// Assembles a beat-locked multi-clip montage `Timeline` from a list of media `AssetID`s
    /// and `BeatMarker`s, alternating transitions automatically across every cut point.
    public static func buildBeatSyncedMontage(
        assetIDs: [AssetID],
        beatMarkers: [BeatMarker],
        totalDuration: MediaTime,
        transitionKinds: [TransitionKind] = [.zoomBlurWhip, .spinWhip(clockwise: true), .flashCut(color: .white), .cubeFlip3D(axis: .horizontal)],
        transitionDuration: MediaTime = MediaTime(seconds: 0.18)
    ) -> [TimelineClip] {
        guard !assetIDs.isEmpty, totalDuration > .zero else { return [] }

        let cuts = beatMarkers
            .map(\.time)
            .filter { $0 > MediaTime(seconds: 0.15) && $0 < totalDuration - MediaTime(seconds: 0.15) }
            .sorted()

        var boundaries: [MediaTime] = [.zero]
        for cut in cuts {
            if let last = boundaries.last, (cut - last).seconds >= 0.15 {
                boundaries.append(cut)
            }
        }
        boundaries.append(totalDuration)

        var clips: [TimelineClip] = []
        let segmentCount = boundaries.count - 1
        for i in 0..<segmentCount {
            let start = boundaries[i]
            let end = boundaries[i + 1]
            let dur = end - start
            guard dur > .zero else { continue }

            let assetID = assetIDs[i % assetIDs.count]
            let isLast = (i == segmentCount - 1)
            let transition: ClipTransition?
            if !isLast && !transitionKinds.isEmpty {
                let kind = transitionKinds[i % transitionKinds.count]
                let safeDur = MediaTime.min(transitionDuration, MediaTime(seconds: dur.seconds * 0.45))
                transition = ClipTransition(kind: kind, duration: safeDur, easing: .cubicBezier(.easeInOut))
            } else {
                transition = nil
            }

            clips.append(TimelineClip(
                name: "Beat Cut \(i + 1)",
                sourceAssetID: assetID,
                timelineStart: start,
                sourceRange: MediaTimeRange(start: .zero, duration: dur),
                transitionOut: transition
            ))
        }
        return clips
    }
}
