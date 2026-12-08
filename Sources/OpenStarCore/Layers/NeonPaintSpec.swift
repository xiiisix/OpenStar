import Foundation

public enum PaintBrushStyle: String, Sendable, Codable, Hashable, CaseIterable {
    case solid
    case dashed
    case calligraphic
    case glowingNeon
}

public struct PaintControlPoint: Sendable, Codable, Hashable {
    public var position: NormalizedPoint
    public var pressure: Double
    public var timeOffsetSeconds: Double

    public init(
        position: NormalizedPoint,
        pressure: Double = 1.0,
        timeOffsetSeconds: Double = 0.0
    ) {
        self.position = position
        self.pressure = min(max(pressure, 0.05), 1.0)
        self.timeOffsetSeconds = max(0.0, timeOffsetSeconds)
    }
}

public struct PaintStroke: Sendable, Codable, Hashable {
    public var id: PaintStrokeID
    public var brushStyle: PaintBrushStyle
    public var color: ColorRGBA
    public var glowColor: ColorRGBA?
    public var glowRadius: Double
    public var lineWidth: Double
    public var dashLength: Double
    public var dashGap: Double
    public var points: [PaintControlPoint]
    /// When `nil`, stroke persists across the layer's full duration;
    /// when non-nil, stroke is bound to that frame index for rotoscope scribble edits.
    public var frameIndex: Int64?
    public var isEraser: Bool

    public init(
        id: PaintStrokeID = PaintStrokeID(),
        brushStyle: PaintBrushStyle = .glowingNeon,
        color: ColorRGBA = .white,
        glowColor: ColorRGBA? = .neonCyan,
        glowRadius: Double = 0.025,
        lineWidth: Double = 0.012,
        dashLength: Double = 0.03,
        dashGap: Double = 0.02,
        points: [PaintControlPoint] = [],
        frameIndex: Int64? = nil,
        isEraser: Bool = false
    ) {
        self.id = id
        self.brushStyle = brushStyle
        self.color = color
        self.glowColor = glowColor
        self.glowRadius = max(0.0, glowRadius)
        self.lineWidth = max(0.001, lineWidth)
        self.dashLength = max(0.001, dashLength)
        self.dashGap = max(0.001, dashGap)
        self.points = points
        self.frameIndex = frameIndex
        self.isEraser = isEraser
    }
}

public struct NeonPaintSpec: Sendable, Codable, Hashable {
    public var strokes: [PaintStroke]
    public var isFrameByFrameScribble: Bool

    public init(strokes: [PaintStroke] = [], isFrameByFrameScribble: Bool = false) {
        self.strokes = strokes
        self.isFrameByFrameScribble = isFrameByFrameScribble
    }
}
