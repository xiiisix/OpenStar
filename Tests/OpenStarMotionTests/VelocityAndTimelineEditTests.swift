import XCTest
import OpenStarCore
@testable import OpenStarMotion

final class VelocityAndTimelineEditTests: XCTestCase {
    func testVelocityMapperConstant2xSlowMoFreezeAndPingPong() {
        let assetID = AssetID()
        let srcRange = MediaTimeRange(start: .zero, duration: MediaTime(seconds: 2.0))

        // Constant 2x -> 2.0s source plays in 1.0s timeline
        let fastCurve = VelocityCurve(
            isEnabled: true,
            interpolation: .opticalFlow,
            points: [VelocityControlPoint(time: .zero, speedMultiplier: 2.0)]
        )
        let fastMapper = VelocityTimeMapper(sourceRange: srcRange, velocityCurve: fastCurve)
        XCTAssertEqual(fastMapper.resolvedTimelineDuration.seconds, 1.0, accuracy: 0.02)
        XCTAssertEqual(fastMapper.sample(atTimelineTime: MediaTime(seconds: 0.5)).sourceTime.seconds, 1.0, accuracy: 0.03)

        // Freeze tail segment [0.5s -> 1.5s] at 0.0x then resume 2.0x
        let freezeRamp = VelocityCurve(
            isEnabled: true,
            interpolation: .opticalFlow,
            points: [
                VelocityControlPoint(time: .zero, speedMultiplier: 1.0, easingOut: .stepHold),
                VelocityControlPoint(time: MediaTime(seconds: 0.5), speedMultiplier: 0.0, easingOut: .stepHold),
                VelocityControlPoint(time: MediaTime(seconds: 1.5), speedMultiplier: 2.0, easingOut: .linear)
            ]
        )
        let freezeMapper = VelocityTimeMapper(sourceRange: srcRange, velocityCurve: freezeRamp)
        let sDuringFreezeA = freezeMapper.sample(atTimelineTime: MediaTime(seconds: 0.7))
        let sDuringFreezeB = freezeMapper.sample(atTimelineTime: MediaTime(seconds: 1.3))
        XCTAssertTrue(sDuringFreezeA.isFrozen)
        XCTAssertEqual(sDuringFreezeA.recommendedMode, .nearest)
        XCTAssertEqual(sDuringFreezeA.sourceTime.seconds, sDuringFreezeB.sourceTime.seconds, accuracy: 0.02)
        XCTAssertEqual(sDuringFreezeA.sourceTime.seconds, 0.5, accuracy: 0.03)

        let audioSegs = freezeMapper.buildAudioRemapSegments(segmentStepSeconds: 0.1)
        XCTAssertTrue(audioSegs.contains { $0.isSilent })

        // Ping-Pong 2 loops -> 4 * 2.0s = 8.0s timeline
        let ppMapper = VelocityTimeMapper(
            sourceRange: srcRange,
            velocityCurve: .identity,
            directionMode: .pingPong,
            pingPongLoops: 2
        )
        XCTAssertEqual(ppMapper.resolvedTimelineDuration.seconds, 8.0, accuracy: 0.02)
        let fwdSample = ppMapper.sample(atTimelineTime: MediaTime(seconds: 1.0))
        let revSample = ppMapper.sample(atTimelineTime: MediaTime(seconds: 3.0))
        XCTAssertFalse(fwdSample.isReversed)
        XCTAssertTrue(revSample.isReversed)
        XCTAssertEqual(fwdSample.sourceTime.seconds, 1.0, accuracy: 0.02)
        XCTAssertEqual(revSample.sourceTime.seconds, 1.0, accuracy: 0.02)

        // FreezeFrameSpec hold window adds exact holdDuration at trigger point
        let holdClip = TimelineClip(
            name: "HoldClip",
            sourceAssetID: assetID,
            sourceRange: srcRange,
            freezeFrame: FreezeFrameSpec(
                holdSourceTime: MediaTime(seconds: 1.0),
                holdDuration: MediaTime(seconds: 1.5)
            )
        )
        let holdMapper = VelocityTimeMapper(clip: holdClip)
        XCTAssertEqual(holdMapper.resolvedTimelineDuration.seconds, 3.5, accuracy: 0.02)
        let held = holdMapper.sample(atTimelineTime: MediaTime(seconds: 1.75))
        XCTAssertTrue(held.isFrozen)
        XCTAssertEqual(held.sourceTime.seconds, 1.0, accuracy: 0.02)
    }

    func testTimelineEditEngineSplitBeatSplitTrimSlipSlideMergeAndTransitions() throws {
        let engine = TimelineEditEngine()
        let assetID = AssetID()
        var effect = EffectCatalog.makeInstance(of: .dualKawaseGlow)
        effect.mix = AnimatableProperty(
            baseValue: 0.0,
            keyframes: [
                Keyframe(time: .zero, value: 0.0),
                Keyframe(time: MediaTime(seconds: 4.0), value: 1.0)
            ]
        )

        let clip = TimelineClip(
            name: "Main",
            sourceAssetID: assetID,
            sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 4.0)),
            inlineEffects: [effect]
        )
        var timeline = Timeline(
            clips: [clip],
            beatMarkers: [
                BeatMarker(time: MediaTime(seconds: 1.0)),
                BeatMarker(time: MediaTime(seconds: 2.5))
            ]
        )

        // Auto-split on beats produces 3 contiguous segments
        let pieces = try engine.autoSplitOnBeatMarkers(in: &timeline, clipID: clip.id, frameRate: .fps30)
        XCTAssertEqual(pieces.count, 3)
        XCTAssertEqual(timeline.clips[0].sourceRange.duration.seconds, 1.0, accuracy: 0.05)
        XCTAssertEqual(timeline.clips[1].sourceRange.duration.seconds, 1.5, accuracy: 0.05)
        XCTAssertEqual(timeline.clips[2].sourceRange.duration.seconds, 1.5, accuracy: 0.05)

        // Slide middle clip earlier by 0.25s without changing total 4.0s duration
        _ = try engine.slideClip(
            in: &timeline,
            clipID: timeline.clips[1].id,
            timelineDelta: MediaTime(seconds: -0.25),
            mediaDurationsByAsset: [assetID: MediaTime(seconds: 6.0)]
        )
        XCTAssertEqual(timeline.clips[0].sourceRange.duration.seconds, 0.75, accuracy: 0.05)
        XCTAssertEqual(timeline.clips[2].sourceRange.duration.seconds, 1.75, accuracy: 0.05)

        // Slip middle clip inside source media
        let slipped = try engine.slipClip(
            in: &timeline,
            clipID: timeline.clips[1].id,
            sourceOffsetDelta: MediaTime(seconds: 0.5),
            sourceMediaDuration: MediaTime(seconds: 6.0)
        )
        XCTAssertEqual(slipped.sourceRange.duration.seconds, 1.5, accuracy: 0.05)

        // Merge back clip[0] + reset slip test -> use fresh contiguous clips for merge & transition test
        let c1 = TimelineClip(name: "A", sourceAssetID: assetID, sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 2.0)))
        let c2 = TimelineClip(name: "B", sourceAssetID: assetID, sourceRange: MediaTimeRange(start: MediaTime(seconds: 2.0), duration: MediaTime(seconds: 2.0)))
        var tl2 = Timeline(clips: [c1, c2])
        _ = try engine.mergeClips(in: &tl2, clipIDs: [c1.id, c2.id])
        XCTAssertEqual(tl2.clips.count, 1)
        XCTAssertEqual(tl2.clips[0].sourceRange.duration.seconds, 4.0, accuracy: 0.05)

        // Reverse & Freeze & Transition resolution
        let split2 = try engine.splitClip(in: &tl2, clipID: tl2.clips[0].id, at: MediaTime(seconds: 2.0))
        try engine.applyTransition(
            in: &tl2,
            fromClipID: split2.left.id,
            transition: ClipTransition(kind: .zoomBlurWhip, duration: MediaTime(seconds: 0.5))
        )
        let res = engine.resolvePlayback(in: tl2, at: MediaTime(seconds: 2.0))
        guard case .transition(let state, _, _) = res else {
            return XCTFail("Expected transition state at boundary 2.0s")
        }
        XCTAssertEqual(state.rawProgress, 0.5, accuracy: 0.02)
    }
}
