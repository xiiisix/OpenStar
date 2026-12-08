import Foundation
import OpenStarCore
import OpenStarMetal

public struct ActiveTransitionState: Sendable, Hashable {
    public var outgoingClip: TimelineClip
    public var incomingClip: TimelineClip
    public var transition: ClipTransition
    public var rawProgress: Double
    public var easedProgress: Double

    public init(
        outgoingClip: TimelineClip,
        incomingClip: TimelineClip,
        transition: ClipTransition,
        rawProgress: Double,
        easedProgress: Double
    ) {
        self.outgoingClip = outgoingClip
        self.incomingClip = incomingClip
        self.transition = transition
        self.rawProgress = rawProgress
        self.easedProgress = easedProgress
    }
}

public enum PlaybackResolution: Sendable, Hashable {
    case empty
    case single(clip: TimelineClip, clipLocalTime: MediaTime)
    case transition(
        ActiveTransitionState,
        outgoingLocalTime: MediaTime,
        incomingLocalTime: MediaTime
    )
}

/// Pure, deterministic timeline editing engine implementing Split, Auto-Split on Beats,
/// Trim (ripple/overwrite), Slip, Slide, Merge/Combine, Reverse/Ping-Pong, Freeze Frame,
/// Transitions, and frame-exact Playback Resolution.
public struct TimelineEditEngine: Sendable {
    public static let minimumClipDuration: MediaTime = MediaTime(value: 2000, timescale: MediaTime.canonicalTimescale) // 1 frame at 30fps (~0.033s)

    public init() {}

    // MARK: - Split & Auto-Split on Beat Markers

    @discardableResult
    public func splitClip(
        in timeline: inout Timeline,
        clipID: ClipID,
        at splitTime: MediaTime,
        frameRate: FrameRate = .fps30
    ) throws -> (left: TimelineClip, right: TimelineClip) {
        guard let index = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) was not found on timeline.")
        }
        let clip = timeline.clips[index]
        let mapper = VelocityTimeMapper(clip: clip, sourceFrameRate: frameRate)
        let clipDur = mapper.resolvedTimelineDuration
        let localSplit = splitTime - clip.timelineStart

        guard localSplit > Self.minimumClipDuration && (clipDur - localSplit) > Self.minimumClipDuration else {
            throw OpenStarMotionError.invalidClipEdit(
                "Split point \(splitTime.seconds)s is too close to clip boundaries."
            )
        }
        guard clip.directionMode != .pingPong else {
            throw OpenStarMotionError.invalidClipEdit("Convert Ping-Pong clip to Forward/Reverse before splitting.")
        }

        let sample = mapper.sample(atTimelineTime: localSplit)
        let sourceSplit = KeyframeTrackOps.quantize(sample.sourceTime, to: frameRate)
            .clamped(to: clip.sourceRange)

        let leftSource: MediaTimeRange
        let rightSource: MediaTimeRange
        if clip.directionMode == .reverse {
            leftSource = MediaTimeRange(start: sourceSplit, end: clip.sourceRange.end)
            rightSource = MediaTimeRange(start: clip.sourceRange.start, end: sourceSplit)
        } else {
            leftSource = MediaTimeRange(start: clip.sourceRange.start, end: sourceSplit)
            rightSource = MediaTimeRange(start: sourceSplit, end: clip.sourceRange.end)
        }

        guard leftSource.duration > .zero && rightSource.duration > .zero else {
            throw OpenStarMotionError.invalidClipEdit("Split point yielded an empty source range.")
        }

        let (leftVel, rightVel) = splitVelocityCurve(clip.velocityCurve, at: localSplit)
        let (leftFX, rightFX) = splitEffects(clip.inlineEffects, at: localSplit)
        let (leftVol, rightVol) = splitDoubleTrack(clip.audioVolume, at: localSplit)

        var leftFreeze: FreezeFrameSpec?
        var rightFreeze: FreezeFrameSpec?
        if let freeze = clip.freezeFrame {
            if localSplit.seconds >= mapper.freezeTriggerTimelineSeconds + freeze.holdDuration.seconds {
                leftFreeze = freeze
            } else {
                rightFreeze = freeze
            }
        }

        var left = clip
        left.sourceRange = leftSource
        left.velocityCurve = leftVel
        left.inlineEffects = leftFX
        left.audioVolume = leftVol
        left.freezeFrame = leftFreeze
        left.transitionOut = nil
        if left.bakeState == .fresh {
            left.bakeState = .stale
        }

        let leftResolvedDur = VelocityTimeMapper(clip: left, sourceFrameRate: frameRate).resolvedTimelineDuration
        var right = TimelineClip(
            id: ClipID(),
            name: "\(clip.name) (Split)",
            sourceAssetID: clip.sourceAssetID,
            bakedAssetID: nil,
            recipeID: clip.recipeID,
            bakeState: clip.recipeID == nil ? .unbaked : .stale,
            timelineStart: clip.timelineStart + leftResolvedDur,
            sourceRange: rightSource,
            directionMode: clip.directionMode,
            pingPongLoops: 1,
            velocityCurve: rightVel,
            freezeFrame: rightFreeze,
            transitionOut: clip.transitionOut,
            inlineEffects: rightFX,
            onionSkinConfig: clip.onionSkinConfig,
            audioVolume: rightVol,
            isMuted: clip.isMuted
        )

        timeline.clips[index] = left
        timeline.clips.insert(right, at: index + 1)
        reflowStartTimes(in: &timeline, frameRate: frameRate)
        right = timeline.clips[index + 1]
        return (timeline.clips[index], right)
    }

    @discardableResult
    public func autoSplitOnBeatMarkers(
        in timeline: inout Timeline,
        clipID: ClipID,
        frameRate: FrameRate = .fps30
    ) throws -> [TimelineClip] {
        guard let initialIdx = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) was not found.")
        }
        let targetRange = timeline.clips[initialIdx].timelineRange
        let sortedBeats = timeline.beatMarkers
            .map(\.time)
            .filter { $0 > targetRange.start + Self.minimumClipDuration && $0 < targetRange.end - Self.minimumClipDuration }
            .sorted()

        guard !sortedBeats.isEmpty else {
            return [timeline.clips[initialIdx]]
        }

        var resultingClips: [TimelineClip] = []
        var activeClipID = clipID
        for beatTime in sortedBeats {
            let splitResult = try splitClip(in: &timeline, clipID: activeClipID, at: beatTime, frameRate: frameRate)
            resultingClips.append(splitResult.left)
            activeClipID = splitResult.right.id
        }
        if let tail = timeline.clips.first(where: { $0.id == activeClipID }) {
            resultingClips.append(tail)
        }
        return resultingClips
    }

    // MARK: - Trim, Slip & Slide

    @discardableResult
    public func trimClip(
        in timeline: inout Timeline,
        clipID: ClipID,
        newTimelineStart: MediaTime? = nil,
        newTimelineEnd: MediaTime? = nil,
        sourceMediaDuration: MediaTime,
        ripple: Bool = true,
        frameRate: FrameRate = .fps30
    ) throws -> TimelineClip {
        guard let index = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        var clip = timeline.clips[index]
        let oldStart = clip.timelineStart
        let oldEnd = clip.timelineRange.end

        let targetStart = MediaTime.max(.zero, newTimelineStart ?? oldStart)
        let targetEnd = newTimelineEnd ?? oldEnd
        guard targetEnd - targetStart >= Self.minimumClipDuration else {
            throw OpenStarMotionError.invalidClipEdit("Trimmed clip duration cannot be smaller than one frame.")
        }

        let startDelta = targetStart - oldStart
        let endDelta = targetEnd - oldEnd

        var newSrcStart = clip.sourceRange.start + startDelta
        var newSrcEnd = clip.sourceRange.end + endDelta

        newSrcStart = MediaTime.max(.zero, MediaTime.min(newSrcStart, sourceMediaDuration - Self.minimumClipDuration))
        newSrcEnd = MediaTime.min(sourceMediaDuration, MediaTime.max(newSrcEnd, newSrcStart + Self.minimumClipDuration))

        clip.sourceRange = MediaTimeRange(start: newSrcStart, end: newSrcEnd)
        clip.timelineStart = ripple ? oldStart : targetStart
        if startDelta != .zero {
            for i in clip.inlineEffects.indices {
                clip.inlineEffects[i].mix = shiftedTrack(clip.inlineEffects[i].mix, by: -startDelta)
                for (key, prop) in clip.inlineEffects[i].parameters {
                    clip.inlineEffects[i].parameters[key] = shiftedTrack(prop, by: -startDelta)
                }
            }
        }
        if clip.bakeState == .fresh {
            clip.bakeState = .stale
        }

        timeline.clips[index] = clip
        if ripple {
            reflowStartTimes(in: &timeline, frameRate: frameRate)
        }
        return timeline.clips[index]
    }

    @discardableResult
    public func slipClip(
        in timeline: inout Timeline,
        clipID: ClipID,
        sourceOffsetDelta: MediaTime,
        sourceMediaDuration: MediaTime
    ) throws -> TimelineClip {
        guard let index = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        var clip = timeline.clips[index]
        let span = clip.sourceRange.duration
        guard span <= sourceMediaDuration else {
            throw OpenStarMotionError.invalidClipEdit("Source clip duration exceeds underlying media duration.")
        }

        let maxStart = sourceMediaDuration - span
        let proposedStart = clip.sourceRange.start + sourceOffsetDelta
        let clampedStart = MediaTime.max(.zero, MediaTime.min(proposedStart, maxStart))
        clip.sourceRange = MediaTimeRange(start: clampedStart, duration: span)
        if clip.bakeState == .fresh {
            clip.bakeState = .stale
        }
        timeline.clips[index] = clip
        return clip
    }

    @discardableResult
    public func slideClip(
        in timeline: inout Timeline,
        clipID: ClipID,
        timelineDelta: MediaTime,
        mediaDurationsByAsset: [AssetID: MediaTime] = [:]
    ) throws -> TimelineClip {
        guard let index = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        guard timelineDelta != .zero else { return timeline.clips[index] }

        var delta = timelineDelta
        if index > 0 {
            let prev = timeline.clips[index - 1]
            let prevMaxAdd: MediaTime
            if let dur = mediaDurationsByAsset[prev.sourceAssetID] {
                prevMaxAdd = MediaTime.max(.zero, dur - prev.sourceRange.end)
            } else {
                prevMaxAdd = MediaTime(seconds: 3600.0)
            }
            let prevMaxSub = MediaTime.max(.zero, prev.sourceRange.duration - Self.minimumClipDuration)
            delta = MediaTime.min(delta, prevMaxAdd)
            delta = MediaTime.max(delta, MediaTime(value: -prevMaxSub.value, timescale: prevMaxSub.timescale))
        } else if delta < .zero {
            delta = MediaTime.max(delta, MediaTime(value: -timeline.clips[index].timelineStart.value, timescale: timeline.clips[index].timelineStart.timescale))
        }

        if index + 1 < timeline.clips.count {
            let next = timeline.clips[index + 1]
            let nextMaxTrimRight = MediaTime.max(.zero, next.sourceRange.duration - Self.minimumClipDuration)
            let nextMaxExtendLeft = next.sourceRange.start
            delta = MediaTime.min(delta, nextMaxTrimRight)
            delta = MediaTime.max(delta, MediaTime(value: -nextMaxExtendLeft.value, timescale: nextMaxExtendLeft.timescale))
        }

        if index > 0 {
            var prev = timeline.clips[index - 1]
            prev.sourceRange = MediaTimeRange(
                start: prev.sourceRange.start,
                duration: prev.sourceRange.duration + delta
            )
            timeline.clips[index - 1] = prev
        }

        timeline.clips[index].timelineStart = timeline.clips[index].timelineStart + delta

        if index + 1 < timeline.clips.count {
            var next = timeline.clips[index + 1]
            next.sourceRange = MediaTimeRange(
                start: next.sourceRange.start + delta,
                duration: next.sourceRange.duration - delta
            )
            next.timelineStart = next.timelineStart + delta
            timeline.clips[index + 1] = next
        }

        return timeline.clips[index]
    }

    // MARK: - Merge, Reverse / Ping-Pong & Freeze Frame

    @discardableResult
    public func mergeClips(
        in timeline: inout Timeline,
        clipIDs: [ClipID],
        frameRate: FrameRate = .fps30
    ) throws -> TimelineClip {
        guard clipIDs.count >= 2 else {
            throw OpenStarMotionError.invalidClipEdit("Select at least two consecutive clips to merge.")
        }

        let indices = clipIDs.compactMap { id in timeline.clips.firstIndex(where: { $0.id == id }) }.sorted()
        guard indices.count == clipIDs.count else {
            throw OpenStarMotionError.invalidClipEdit("One or more clip IDs were not found.")
        }
        for i in 1..<indices.count where indices[i] != indices[i - 1] + 1 {
            throw OpenStarMotionError.invalidClipEdit("Merged clips must be adjacent on the timeline.")
        }

        let slice = indices.map { timeline.clips[$0] }
        let assetID = slice[0].sourceAssetID
        for c in slice where c.sourceAssetID != assetID || c.directionMode != slice[0].directionMode {
            throw OpenStarMotionError.invalidClipEdit(
                "Merging clips with different source assets or directions requires baking first."
            )
        }

        var mergedStart = slice[0].sourceRange.start
        var mergedEnd = slice[0].sourceRange.end
        for i in 1..<slice.count {
            let prev = slice[i - 1]
            let curr = slice[i]
            let gap = abs(curr.sourceRange.start.seconds - prev.sourceRange.end.seconds)
            if prev.directionMode == .forward && gap <= 0.1 {
                mergedStart = MediaTime.min(mergedStart, curr.sourceRange.start)
                mergedEnd = MediaTime.max(mergedEnd, curr.sourceRange.end)
            } else {
                throw OpenStarMotionError.invalidClipEdit("Only contiguous segments of the same clip can be fused directly.")
            }
        }

        var merged = slice[0]
        merged.id = ClipID()
        merged.sourceRange = MediaTimeRange(start: mergedStart, end: mergedEnd)
        merged.transitionOut = slice.last?.transitionOut
        merged.bakeState = merged.recipeID == nil ? .unbaked : .stale

        // Combine velocity control points across the merged span
        var combinedPoints: [VelocityControlPoint] = []
        var offsetAcc = MediaTime.zero
        for clip in slice {
            if clip.velocityCurve.isEnabled {
                for pt in clip.velocityCurve.points {
                    combinedPoints.append(
                        VelocityControlPoint(
                            id: KeyframeID(),
                            time: pt.time + offsetAcc,
                            speedMultiplier: pt.speedMultiplier,
                            easingOut: pt.easingOut
                        )
                    )
                }
            }
            offsetAcc = offsetAcc + VelocityTimeMapper(clip: clip, sourceFrameRate: frameRate).resolvedTimelineDuration
        }
        if !combinedPoints.isEmpty {
            merged.velocityCurve = VelocityCurve(
                isEnabled: true,
                interpolation: slice[0].velocityCurve.interpolation,
                points: combinedPoints
            )
        }

        timeline.clips.removeSubrange(indices.first!...indices.last!)
        timeline.clips.insert(merged, at: indices.first!)
        reflowStartTimes(in: &timeline, frameRate: frameRate)
        return timeline.clips[indices.first!]
    }

    @discardableResult
    public func setPlaybackDirection(
        in timeline: inout Timeline,
        clipID: ClipID,
        mode: PlaybackDirectionMode,
        pingPongLoops: Int = 1,
        mirrorEffectKeyframes: Bool = true,
        frameRate: FrameRate = .fps30
    ) throws -> TimelineClip {
        guard let index = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        var clip = timeline.clips[index]
        let oldDuration = VelocityTimeMapper(clip: clip, sourceFrameRate: frameRate).resolvedTimelineDuration
        let togglingReverse = (clip.directionMode == .reverse) != (mode == .reverse)

        clip.directionMode = mode
        clip.pingPongLoops = max(1, pingPongLoops)
        if togglingReverse && mirrorEffectKeyframes {
            for i in clip.inlineEffects.indices {
                KeyframeTrackOps.reverseKeyframes(in: &clip.inlineEffects[i].mix, clipDuration: oldDuration)
                for (key, var prop) in clip.inlineEffects[i].parameters {
                    KeyframeTrackOps.reverseKeyframes(in: &prop, clipDuration: oldDuration)
                    clip.inlineEffects[i].parameters[key] = prop
                }
            }
        }
        if clip.bakeState == .fresh {
            clip.bakeState = .stale
        }
        timeline.clips[index] = clip
        reflowStartTimes(in: &timeline, frameRate: frameRate)
        return timeline.clips[index]
    }

    @discardableResult
    public func insertFreezeFrame(
        in timeline: inout Timeline,
        clipID: ClipID,
        atTimelineTime: MediaTime,
        holdDuration: MediaTime,
        sourceFrameRate: FrameRate = .fps30
    ) throws -> TimelineClip {
        guard holdDuration > .zero else {
            throw OpenStarMotionError.invalidClipEdit("Freeze hold duration must be greater than zero.")
        }
        guard let index = timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(clipID.rawValue) not found.")
        }
        var clip = timeline.clips[index]
        let localTime = MediaTime.max(.zero, atTimelineTime - clip.timelineStart)
        let mapper = VelocityTimeMapper(clip: clip, sourceFrameRate: sourceFrameRate)
        let holdSourceTime = mapper.sample(atTimelineTime: localTime).sourceTime.clamped(to: clip.sourceRange)

        clip.freezeFrame = FreezeFrameSpec(
            holdSourceTime: holdSourceTime,
            holdDuration: holdDuration
        )
        if clip.bakeState == .fresh {
            clip.bakeState = .stale
        }
        timeline.clips[index] = clip
        reflowStartTimes(in: &timeline, frameRate: sourceFrameRate)
        return timeline.clips[index]
    }

    // MARK: - Transitions & Playback Resolution

    public func applyTransition(
        in timeline: inout Timeline,
        fromClipID: ClipID,
        transition: ClipTransition?,
        frameRate: FrameRate = .fps30
    ) throws {
        guard let index = timeline.clips.firstIndex(where: { $0.id == fromClipID }) else {
            throw OpenStarMotionError.invalidClipEdit("Clip \(fromClipID.rawValue) not found.")
        }
        guard var newTransition = transition else {
            timeline.clips[index].transitionOut = nil
            return
        }

        let outDur = VelocityTimeMapper(clip: timeline.clips[index], sourceFrameRate: frameRate).resolvedTimelineDuration
        let maxHalfDur: MediaTime
        if index + 1 < timeline.clips.count {
            let inDur = VelocityTimeMapper(clip: timeline.clips[index + 1], sourceFrameRate: frameRate).resolvedTimelineDuration
            let minClipDur = MediaTime.min(outDur, inDur)
            maxHalfDur = MediaTime(seconds: minClipDur.seconds * 0.5)
        } else {
            maxHalfDur = MediaTime(seconds: outDur.seconds * 0.5)
        }

        if newTransition.duration > maxHalfDur {
            newTransition.duration = maxHalfDur
        }
        timeline.clips[index].transitionOut = newTransition
    }

    public func resolvePlayback(
        in timeline: Timeline,
        at playhead: MediaTime,
        frameRate: FrameRate = .fps30,
        evaluator: any EasingEvaluator = PrecisionEasingEvaluator()
    ) -> PlaybackResolution {
        guard !timeline.clips.isEmpty else { return .empty }

        // First check centered boundary transitions between clip[i] and clip[i+1]
        for idx in 0..<(timeline.clips.count - 1) {
            let outClip = timeline.clips[idx]
            let inClip = timeline.clips[idx + 1]
            guard let transition = outClip.transitionOut, transition.duration > .zero else { continue }

            let outDur = VelocityTimeMapper(clip: outClip, sourceFrameRate: frameRate).resolvedTimelineDuration
            let inDur = VelocityTimeMapper(clip: inClip, sourceFrameRate: frameRate).resolvedTimelineDuration
            let effectiveDurSec = min(transition.duration.seconds, 0.5 * min(outDur.seconds, inDur.seconds))
            guard effectiveDurSec > 1e-6 else { continue }

            let boundary = outClip.timelineStart + outDur
            let halfSpan = MediaTime(seconds: effectiveDurSec * 0.5)
            let winStart = boundary - halfSpan
            let winEnd = boundary + halfSpan

            if playhead >= winStart && playhead < winEnd {
                let rawProgress = min(max((playhead - winStart).seconds / effectiveDurSec, 0.0), 1.0)
                let easedProgress = evaluator.evaluate(easing: transition.easing, t: rawProgress)
                let outLocal = MediaTime.max(.zero, MediaTime.min(playhead - outClip.timelineStart, outDur))
                let inLocal = MediaTime.max(.zero, MediaTime.min(playhead - inClip.timelineStart, inDur))
                let state = ActiveTransitionState(
                    outgoingClip: outClip,
                    incomingClip: inClip,
                    transition: transition,
                    rawProgress: rawProgress,
                    easedProgress: easedProgress
                )
                return .transition(state, outgoingLocalTime: outLocal, incomingLocalTime: inLocal)
            }
        }

        for clip in timeline.clips {
            let dur = VelocityTimeMapper(clip: clip, sourceFrameRate: frameRate).resolvedTimelineDuration
            let end = clip.timelineStart + dur
            if playhead >= clip.timelineStart && playhead < end {
                return .single(clip: clip, clipLocalTime: playhead - clip.timelineStart)
            }
        }

        if let last = timeline.clips.last {
            let dur = VelocityTimeMapper(clip: last, sourceFrameRate: frameRate).resolvedTimelineDuration
            if playhead >= last.timelineStart + dur {
                return .single(clip: last, clipLocalTime: dur)
            }
        }
        return .empty
    }

    // MARK: - Private Helpers

    private func reflowStartTimes(in timeline: inout Timeline, frameRate: FrameRate) {
        var cursor = MediaTime.zero
        for idx in timeline.clips.indices {
            timeline.clips[idx].timelineStart = cursor
            let dur = VelocityTimeMapper(clip: timeline.clips[idx], sourceFrameRate: frameRate).resolvedTimelineDuration
            cursor = cursor + dur
        }
    }

    private func splitVelocityCurve(
        _ curve: VelocityCurve,
        at localSplit: MediaTime
    ) -> (left: VelocityCurve, right: VelocityCurve) {
        guard curve.isEnabled, !curve.points.isEmpty else {
            return (curve, curve)
        }
        let leftPts = curve.points.filter { $0.time <= localSplit }
        let rightPts = curve.points
            .filter { $0.time >= localSplit }
            .map {
                VelocityControlPoint(
                    id: KeyframeID(),
                    time: $0.time - localSplit,
                    speedMultiplier: $0.speedMultiplier,
                    easingOut: $0.easingOut
                )
            }

        let leftCurve = VelocityCurve(
            isEnabled: !leftPts.isEmpty,
            interpolation: curve.interpolation,
            points: leftPts
        )
        let rightCurve = VelocityCurve(
            isEnabled: !rightPts.isEmpty,
            interpolation: curve.interpolation,
            points: rightPts
        )
        return (leftCurve, rightCurve)
    }

    private func splitEffects(
        _ effects: [EffectInstance],
        at localSplit: MediaTime
    ) -> (left: [EffectInstance], right: [EffectInstance]) {
        var leftList: [EffectInstance] = []
        var rightList: [EffectInstance] = []

        for fx in effects {
            var lFX = fx
            var rFX = fx
            rFX.id = EffectInstanceID()

            let mixPair = splitDoubleTrack(fx.mix, at: localSplit)
            lFX.mix = mixPair.left
            rFX.mix = mixPair.right

            for (key, prop) in fx.parameters {
                let leftKfs = prop.keyframes.filter { $0.time <= localSplit }
                let rightKfs = prop.keyframes
                    .filter { $0.time >= localSplit }
                    .map {
                        Keyframe(id: KeyframeID(), time: $0.time - localSplit, value: $0.value, easingOut: $0.easingOut)
                    }
                lFX.parameters[key] = AnimatableProperty(baseValue: prop.baseValue, keyframes: leftKfs)
                rFX.parameters[key] = AnimatableProperty(baseValue: prop.baseValue, keyframes: rightKfs)
            }
            leftList.append(lFX)
            rightList.append(rFX)
        }
        return (leftList, rightList)
    }

    private func splitDoubleTrack(
        _ prop: AnimatableProperty<Double>,
        at localSplit: MediaTime
    ) -> (left: AnimatableProperty<Double>, right: AnimatableProperty<Double>) {
        guard prop.isAnimated else { return (prop, prop) }
        let boundaryVal = KeyframeTrackOps.evaluateTrack(prop, at: localSplit).value
        let leftKfs = prop.keyframes.filter { $0.time <= localSplit }
        let rightKfs = prop.keyframes
            .filter { $0.time >= localSplit }
            .map { Keyframe(id: KeyframeID(), time: $0.time - localSplit, value: $0.value, easingOut: $0.easingOut) }
        let leftProp = AnimatableProperty(baseValue: prop.baseValue, keyframes: leftKfs)
        let rightProp = AnimatableProperty(baseValue: boundaryVal, keyframes: rightKfs)
        return (leftProp, rightProp)
    }

    private func shiftedTrack<V: Sendable & Codable & Hashable>(
        _ prop: AnimatableProperty<V>,
        by delta: MediaTime
    ) -> AnimatableProperty<V> {
        var copy = prop
        KeyframeTrackOps.shiftKeyframes(in: &copy, by: delta)
        return copy
    }
}
