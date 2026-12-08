import Foundation

/// All 8 layer kinds supported inside OpenStar Multi-Layer compositions.
public enum LayerKind: Sendable, Codable, Hashable {
    case video(assetID: AssetID, sourceOffset: MediaTime)
    case photo(assetID: AssetID)
    case liveCamera
    case text3D(TypographySpec)
    case neonPaint(NeonPaintSpec)
    case generator(GeneratorSpec)
    case adjustment
    case nullController
}

/// A single composited layer inside a `MultiLayerComposition` (up to 16+ simultaneous layers).
public struct Layer: Sendable, Codable, Hashable {
    public var id: LayerID
    public var name: String
    public var zIndex: Int
    public var isVisible: Bool
    public var isLocked: Bool
    public var isMuted: Bool
    public var kind: LayerKind
    /// Optional parent `LayerID` (another visual layer or `.nullController`) for transform/opacity inheritance.
    public var parentLayerID: LayerID?
    public var timeRange: MediaTimeRange
    public var transform: Transform3D
    public var opacity: AnimatableProperty<Double>
    public var crop: AnimatableProperty<CropInsets>
    public var blendMode: BlendMode
    public var chromaKey: ChromaKeyConfig?
    public var lumaKey: LumaKeyConfig?
    public var masks: [LayerMask]
    public var trackMatte: TrackMatteSpec
    public var effects: [EffectInstance]
    public var gyroParallax: GyroParallaxLink?
    public var motionTrackBinding: MotionTrackID?

    public init(
        id: LayerID = LayerID(),
        name: String,
        zIndex: Int = 0,
        isVisible: Bool = true,
        isLocked: Bool = false,
        isMuted: Bool = false,
        kind: LayerKind,
        parentLayerID: LayerID? = nil,
        timeRange: MediaTimeRange = MediaTimeRange(start: .zero, duration: MediaTime(seconds: 5.0)),
        transform: Transform3D = Transform3D(),
        opacity: AnimatableProperty<Double> = AnimatableProperty(baseValue: 1.0),
        crop: AnimatableProperty<CropInsets> = AnimatableProperty(baseValue: .zero),
        blendMode: BlendMode = .normal,
        chromaKey: ChromaKeyConfig? = nil,
        lumaKey: LumaKeyConfig? = nil,
        masks: [LayerMask] = [],
        trackMatte: TrackMatteSpec = .none,
        effects: [EffectInstance] = [],
        gyroParallax: GyroParallaxLink? = nil,
        motionTrackBinding: MotionTrackID? = nil
    ) {
        self.id = id
        self.name = name
        self.zIndex = zIndex
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.isMuted = isMuted
        self.kind = kind
        self.parentLayerID = parentLayerID
        self.timeRange = timeRange
        self.transform = transform
        self.opacity = opacity
        self.crop = crop
        self.blendMode = blendMode
        self.chromaKey = chromaKey
        self.lumaKey = lumaKey
        self.masks = masks
        self.trackMatte = trackMatte
        self.effects = effects
        self.gyroParallax = gyroParallax
        self.motionTrackBinding = motionTrackBinding
    }
}
