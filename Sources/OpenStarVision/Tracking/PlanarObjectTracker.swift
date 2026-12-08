import Foundation
@preconcurrency import CoreVideo
@preconcurrency import Vision
import CoreGraphics
import OpenStarCore
import OpenStarMetal

/// Converts between OpenStar top-left normalized `[0, 1]` coordinates and Apple Vision's
/// bottom-left normalized `[0, 1]` coordinates.
public enum VisionCoordinateBridge {
    public static func toVisionRect(_ rect: OpenStarCore.NormalizedRect) -> CGRect {
        let clampedX = min(max(rect.x, 0.0), 1.0)
        let clampedY = min(max(rect.y, 0.0), 1.0)
        let clampedW = min(max(rect.width, 0.0), 1.0 - clampedX)
        let clampedH = min(max(rect.height, 0.0), 1.0 - clampedY)
        return CGRect(
            x: clampedX,
            y: max(0.0, 1.0 - (clampedY + clampedH)),
            width: clampedW,
            height: clampedH
        )
    }

    public static func fromVisionRect(_ rect: CGRect) -> OpenStarCore.NormalizedRect {
        let clampedX = min(max(Double(rect.origin.x), 0.0), 1.0)
        let clampedBottom = min(max(Double(rect.origin.y), 0.0), 1.0)
        let clampedW = min(max(Double(rect.size.width), 0.0), 1.0 - clampedX)
        let clampedH = min(max(Double(rect.size.height), 0.0), 1.0 - clampedBottom)
        let topY = max(0.0, 1.0 - (clampedBottom + clampedH))
        return OpenStarCore.NormalizedRect(
            x: clampedX,
            y: topY,
            width: clampedW,
            height: clampedH
        )
    }
}

/// Pure mathematical solvers for 2-point planar position/scale/rotation estimation,
/// continuous angle unwrapping across ±180°, and zero-phase trajectory smoothing.
public enum PlanarTrackMath {
    public static func twoPointTransform(
        referenceA: OpenStarCore.NormalizedPoint,
        referenceB: OpenStarCore.NormalizedPoint,
        currentA: OpenStarCore.NormalizedPoint,
        currentB: OpenStarCore.NormalizedPoint,
        previousRotationDegrees: Double = 0.0
    ) -> (position: OpenStarCore.NormalizedPoint, scale: Double, rotationDegrees: Double) {
        let mid = OpenStarCore.NormalizedPoint(
            x: 0.5 * (currentA.x + currentB.x),
            y: 0.5 * (currentA.y + currentB.y)
        )

        let refDX = referenceB.x - referenceA.x
        let refDY = referenceB.y - referenceA.y
        let curDX = currentB.x - currentA.x
        let curDY = currentB.y - currentA.y

        let refLen = max(1e-6, hypot(refDX, refDY))
        let curLen = hypot(curDX, curDY)
        let scale = curLen / refLen

        let refAngle = atan2(refDY, refDX)
        let curAngle = atan2(curDY, curDX)
        let rawDeg = (curAngle - refAngle) * (180.0 / Double.pi)

        // Unwrap relative to previousRotationDegrees so continuous spins past ±180° stay smooth
        let diff = wrappedDegreesDelta(rawDeg - previousRotationDegrees)
        let unwrappedDeg = previousRotationDegrees + diff

        return (position: mid, scale: scale, rotationDegrees: unwrappedDeg)
    }

    /// Forward-backward exponential moving average introducing zero temporal phase lag.
    public static func smoothSamples(
        _ samples: [MotionTrackSample],
        smoothing: Double
    ) -> [MotionTrackSample] {
        let clamped = min(max(smoothing, 0.0), 1.0)
        guard clamped > 1e-4, samples.count >= 3 else {
            return samples
        }

        let alpha = 1.0 - clamped * 0.85

        // Forward pass
        var fwd = samples
        for i in 1..<fwd.count {
            fwd[i].position.x = alpha * fwd[i].position.x + (1.0 - alpha) * fwd[i - 1].position.x
            fwd[i].position.y = alpha * fwd[i].position.y + (1.0 - alpha) * fwd[i - 1].position.y
            fwd[i].scale = alpha * fwd[i].scale + (1.0 - alpha) * fwd[i - 1].scale
            fwd[i].rotationDegrees = alpha * fwd[i].rotationDegrees + (1.0 - alpha) * fwd[i - 1].rotationDegrees
        }

        // Backward pass for zero-phase centering
        var bwd = fwd
        for i in (0..<(bwd.count - 1)).reversed() {
            bwd[i].position.x = alpha * bwd[i].position.x + (1.0 - alpha) * bwd[i + 1].position.x
            bwd[i].position.y = alpha * bwd[i].position.y + (1.0 - alpha) * bwd[i + 1].position.y
            bwd[i].scale = alpha * bwd[i].scale + (1.0 - alpha) * bwd[i + 1].scale
            bwd[i].rotationDegrees = alpha * bwd[i].rotationDegrees + (1.0 - alpha) * bwd[i + 1].rotationDegrees
        }
        return bwd
    }

    private static func wrappedDegreesDelta(_ degrees: Double) -> Double {
        var d = degrees.truncatingRemainder(dividingBy: 360.0)
        if d > 180.0 { d -= 360.0 }
        if d < -180.0 { d += 360.0 }
        return d
    }
}

/// Stateful `VNTrackObjectRequest` tracking session capturing planar motion across video frames.
public final class ObjectTrackSession: @unchecked Sendable {
    public let sourceLayerID: LayerID
    public let initialBoundingBox: OpenStarCore.NormalizedRect
    public let isPlanarPrecise: Bool
    public let minConfidence: Double

    private let sequenceHandler = VNSequenceRequestHandler()
    private var currentObservation: VNDetectedObjectObservation
    private var recordedSamples: [MotionTrackSample] = []

    public init(
        sourceLayerID: LayerID,
        initialBoundingBox: OpenStarCore.NormalizedRect,
        isPlanarPrecise: Bool = true,
        minConfidence: Double = 0.25
    ) {
        self.sourceLayerID = sourceLayerID
        self.initialBoundingBox = initialBoundingBox
        self.isPlanarPrecise = isPlanarPrecise
        self.minConfidence = min(max(minConfidence, 0.0), 1.0)
        self.currentObservation = VNDetectedObjectObservation(
            boundingBox: VisionCoordinateBridge.toVisionRect(initialBoundingBox)
        )
    }

    public var sampleCount: Int {
        recordedSamples.count
    }

    @discardableResult
    public func processFrame(
        _ pixelBuffer: CVPixelBuffer,
        at time: MediaTime,
        isLastFrame: Bool = false
    ) throws -> MotionTrackSample {
        let request = VNTrackObjectRequest(detectedObjectObservation: currentObservation)
        request.trackingLevel = isPlanarPrecise ? .accurate : .fast
        request.isLastFrame = isLastFrame

        do {
            try sequenceHandler.perform([request], on: pixelBuffer)
        } catch {
            throw OpenStarVisionError.trackingFailed(error.localizedDescription)
        }

        if let observed = request.results?.first as? VNDetectedObjectObservation,
           Double(observed.confidence) >= minConfidence {
            currentObservation = observed
            let rect = VisionCoordinateBridge.fromVisionRect(observed.boundingBox)
            let center = OpenStarCore.NormalizedPoint(
                x: rect.x + rect.width * 0.5,
                y: rect.y + rect.height * 0.5
            )
            let initialArea = max(1e-6, initialBoundingBox.width * initialBoundingBox.height)
            let currentArea = max(1e-6, rect.width * rect.height)
            let scale = sqrt(currentArea / initialArea)
            let sample = MotionTrackSample(
                time: time,
                position: center,
                scale: scale,
                rotationDegrees: recordedSamples.last?.rotationDegrees ?? 0.0,
                confidence: Double(observed.confidence)
            )
            recordedSamples.append(sample)
            return sample
        }

        // Low confidence or brief occlusion: hold previous known position cleanly
        let fallbackPos = recordedSamples.last?.position ?? OpenStarCore.NormalizedPoint(
            x: initialBoundingBox.x + initialBoundingBox.width * 0.5,
            y: initialBoundingBox.y + initialBoundingBox.height * 0.5
        )
        let fallbackScale = recordedSamples.last?.scale ?? 1.0
        let fallbackRot = recordedSamples.last?.rotationDegrees ?? 0.0
        let observedConf = Double((request.results?.first as? VNDetectedObjectObservation)?.confidence ?? 0.0)
        let held = MotionTrackSample(
            time: time,
            position: fallbackPos,
            scale: fallbackScale,
            rotationDegrees: fallbackRot,
            confidence: observedConf
        )
        recordedSamples.append(held)
        return held
    }

    public func finalizeTrackData(
        name: String = "Motion Track",
        applyPosition: Bool = true,
        applyScale: Bool = true,
        applyRotation: Bool = true,
        smoothing: Double = 0.15
    ) -> MotionTrackData {
        MotionTrackData(
            name: name,
            sourceLayerID: sourceLayerID,
            initialBoundingBox: initialBoundingBox,
            samples: recordedSamples,
            applyPosition: applyPosition,
            applyScale: applyScale,
            applyRotation: applyRotation,
            smoothing: smoothing
        )
    }
}

/// Bakes `MotionTrackData` samples onto a target visual `Layer` or `.nullController` parent
/// as `Transform3D` animation keyframes (`TransformMath3D` normalized coordinates).
public enum MotionTrackBaker {
    public static func bakeTrack(
        _ track: MotionTrackData,
        onto layer: inout Layer,
        preserveExistingOffset: Bool = true
    ) {
        layer.motionTrackBinding = track.id
        guard !track.samples.isEmpty else { return }

        let smoothed = PlanarTrackMath.smoothSamples(track.samples, smoothing: track.smoothing)
        let anchorSample = smoothed[0]

        let basePosX = layer.transform.positionX.baseValue
        let basePosY = layer.transform.positionY.baseValue
        let baseScaleX = layer.transform.scaleX.baseValue
        let baseScaleY = layer.transform.scaleY.baseValue
        let baseRotZ = layer.transform.rotationZ.baseValue

        if track.applyPosition {
            for sample in smoothed {
                let targetX: Double
                let targetY: Double
                if preserveExistingOffset {
                    targetX = basePosX + (sample.position.x - anchorSample.position.x) * 2.0
                    targetY = basePosY + (anchorSample.position.y - sample.position.y) * 2.0
                } else {
                    targetX = (sample.position.x - 0.5) * 2.0
                    targetY = (0.5 - sample.position.y) * 2.0
                }
                layer.transform.positionX.upsertKeyframe(Keyframe(time: sample.time, value: targetX, easingOut: .linear))
                layer.transform.positionY.upsertKeyframe(Keyframe(time: sample.time, value: targetY, easingOut: .linear))
            }
        }

        if track.applyScale {
            let anchorScale = max(1e-4, anchorSample.scale)
            for sample in smoothed {
                let relScale = sample.scale / anchorScale
                let sx = preserveExistingOffset ? baseScaleX * relScale : sample.scale
                let sy = preserveExistingOffset ? baseScaleY * relScale : sample.scale
                layer.transform.scaleX.upsertKeyframe(Keyframe(time: sample.time, value: sx, easingOut: .linear))
                layer.transform.scaleY.upsertKeyframe(Keyframe(time: sample.time, value: sy, easingOut: .linear))
            }
        }

        if track.applyRotation {
            for sample in smoothed {
                let targetRot = preserveExistingOffset
                    ? baseRotZ + (sample.rotationDegrees - anchorSample.rotationDegrees)
                    : sample.rotationDegrees
                layer.transform.rotationZ.upsertKeyframe(Keyframe(time: sample.time, value: targetRot, easingOut: .linear))
            }
        }
    }
}
