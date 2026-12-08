import Foundation

public struct MotionTrackSample: Sendable, Codable, Hashable {
    public var time: MediaTime
    public var position: NormalizedPoint
    public var scale: Double
    public var rotationDegrees: Double
    public var confidence: Double

    public init(
        time: MediaTime,
        position: NormalizedPoint,
        scale: Double = 1.0,
        rotationDegrees: Double = 0.0,
        confidence: Double = 1.0
    ) {
        self.time = time
        self.position = position
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.confidence = min(max(confidence, 0.0), 1.0)
    }
}

/// Planar / 2D object tracking data produced by `VNTrackObjectRequest`
/// and baked onto target layers, text, stickers, or Null controllers.
public struct MotionTrackData: Sendable, Codable, Hashable {
    public var id: MotionTrackID
    public var name: String
    public var sourceLayerID: LayerID
    public var initialBoundingBox: NormalizedRect
    public var samples: [MotionTrackSample]
    public var applyPosition: Bool
    public var applyScale: Bool
    public var applyRotation: Bool
    public var smoothing: Double

    public init(
        id: MotionTrackID = MotionTrackID(),
        name: String = "Motion Track",
        sourceLayerID: LayerID,
        initialBoundingBox: NormalizedRect = NormalizedRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2),
        samples: [MotionTrackSample] = [],
        applyPosition: Bool = true,
        applyScale: Bool = true,
        applyRotation: Bool = true,
        smoothing: Double = 0.15
    ) {
        self.id = id
        self.name = name
        self.sourceLayerID = sourceLayerID
        self.initialBoundingBox = initialBoundingBox
        self.samples = samples.sorted { $0.time < $1.time }
        self.applyPosition = applyPosition
        self.applyScale = applyScale
        self.applyRotation = applyRotation
        self.smoothing = min(max(smoothing, 0.0), 1.0)
    }
}
