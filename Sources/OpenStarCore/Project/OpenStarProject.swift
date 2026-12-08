import Foundation

public enum BackgroundFill: Sendable, Codable, Hashable {
    case transparentAlpha
    case solidColor(ColorRGBA)
    case gradient(GradientSpec)
    case checkerboard
    case blurredMirrorFill(blurRadius: Double)
}

public struct CanvasSettings: Sendable, Codable, Hashable {
    public var aspectRatio: AspectRatioPreset
    public var resolution: PixelSize
    public var frameRate: FrameRate
    public var backgroundFill: BackgroundFill

    public init(
        aspectRatio: AspectRatioPreset = .portrait9x16,
        resolution: PixelSize = .hd1080Portrait,
        frameRate: FrameRate = .fps60,
        backgroundFill: BackgroundFill = .solidColor(.black)
    ) {
        self.aspectRatio = aspectRatio
        self.resolution = resolution
        self.frameRate = frameRate
        self.backgroundFill = backgroundFill
    }
}

public enum CameraSpeedPreset: Double, Sendable, Codable, Hashable, CaseIterable {
    case ultraSlow0_3x = 0.3
    case slow0_5x = 0.5
    case normal1x = 1.0
    case fast2x = 2.0
    case turbo3x = 3.0

    public var displayName: String {
        switch self {
        case .ultraSlow0_3x: return "0.3x"
        case .slow0_5x: return "0.5x"
        case .normal1x: return "1x"
        case .fast2x: return "2x"
        case .turbo3x: return "3x"
        }
    }
}

public enum CameraLensOption: String, Sendable, Codable, Hashable, CaseIterable {
    case ultraWide
    case wide
    case telephoto
    case frontTrueDepth
}

public struct CameraCaptureSettings: Sendable, Codable, Hashable {
    public var speedPreset: CameraSpeedPreset
    /// Configurable countdown (`0`, `3`, `5`, `10` seconds).
    public var countdownSeconds: Int
    public var autoStopAtSectionEnd: Bool
    public var stopMotionEnabled: Bool
    public var stopMotionOnionSkinOpacity: Double
    public var preferredLens: CameraLensOption
    public var zoomFactor: Double
    public var exposureBias: Double
    public var torchEnabled: Bool
    public var frontScreenFlashEnabled: Bool
    public var liveEffectChain: [EffectInstance]

    public init(
        speedPreset: CameraSpeedPreset = .normal1x,
        countdownSeconds: Int = 3,
        autoStopAtSectionEnd: Bool = true,
        stopMotionEnabled: Bool = false,
        stopMotionOnionSkinOpacity: Double = 0.4,
        preferredLens: CameraLensOption = .wide,
        zoomFactor: Double = 1.0,
        exposureBias: Double = 0.0,
        torchEnabled: Bool = false,
        frontScreenFlashEnabled: Bool = false,
        liveEffectChain: [EffectInstance] = []
    ) {
        self.speedPreset = speedPreset
        self.countdownSeconds = max(0, countdownSeconds)
        self.autoStopAtSectionEnd = autoStopAtSectionEnd
        self.stopMotionEnabled = stopMotionEnabled
        self.stopMotionOnionSkinOpacity = min(max(stopMotionOnionSkinOpacity, 0.05), 0.95)
        self.preferredLens = preferredLens
        self.zoomFactor = min(max(zoomFactor, 0.5), 5.0)
        self.exposureBias = min(max(exposureBias, -4.0), 4.0)
        self.torchEnabled = torchEnabled
        self.frontScreenFlashEnabled = frontScreenFlashEnabled
        self.liveEffectChain = liveEffectChain
    }
}

public enum ExportCodec: String, Sendable, Codable, Hashable, CaseIterable {
    case h264
    case hevc
    case proRes422
    case proRes4444Alpha

    public var supportsAlphaChannel: Bool {
        self == .proRes4444Alpha
    }

    public var displayName: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC (H.265)"
        case .proRes422: return "Apple ProRes 422"
        case .proRes4444Alpha: return "Apple ProRes 4444 (Alpha)"
        }
    }
}

public enum ExportResolutionPreset: String, Sendable, Codable, Hashable, CaseIterable {
    case p720
    case p1080
    case k2
    case k4
    case custom

    public var shortEdgePixels: Int? {
        switch self {
        case .p720: return 720
        case .p1080: return 1080
        case .k2: return 1440
        case .k4: return 2160
        case .custom: return nil
        }
    }
}

public struct ExportSettings: Sendable, Codable, Hashable {
    public var resolutionPreset: ExportResolutionPreset
    public var frameRate: FrameRate
    public var codec: ExportCodec
    /// Target hardware bitrate in Mbps (`5...100 Mbps`, ignored for ProRes).
    public var bitrateMbps: Double
    public var includeAudio: Bool
    public var preserveHDR: Bool

    public init(
        resolutionPreset: ExportResolutionPreset = .p1080,
        frameRate: FrameRate = .fps60,
        codec: ExportCodec = .hevc,
        bitrateMbps: Double = 35.0,
        includeAudio: Bool = true,
        preserveHDR: Bool = false
    ) {
        self.resolutionPreset = resolutionPreset
        self.frameRate = frameRate
        self.codec = codec
        self.bitrateMbps = min(max(bitrateMbps, 5.0), 100.0)
        self.includeAudio = includeAudio
        self.preserveHDR = preserveHDR
    }
}

/// Root document serialized inside `.openstar` JSON recipe projects.
public struct OpenStarProject: Sendable, Codable, Hashable {
    public var schemaVersion: OpenStarSchemaVersion
    public var id: ProjectID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var canvas: CanvasSettings
    public var assets: [AssetID: MediaAsset]
    public var timeline: Timeline
    public var recipes: [RecipeID: BakeRecipe]
    public var customGraphPresets: [GraphPreset]
    public var cameraSettings: CameraCaptureSettings
    public var exportSettings: ExportSettings

    public init(
        schemaVersion: OpenStarSchemaVersion = .current,
        id: ProjectID = ProjectID(),
        name: String = "Untitled OpenStar",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        canvas: CanvasSettings = CanvasSettings(),
        assets: [AssetID: MediaAsset] = [:],
        timeline: Timeline = Timeline(),
        recipes: [RecipeID: BakeRecipe] = [:],
        customGraphPresets: [GraphPreset] = [],
        cameraSettings: CameraCaptureSettings = CameraCaptureSettings(),
        exportSettings: ExportSettings = ExportSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.canvas = canvas
        self.assets = assets
        self.timeline = timeline
        self.recipes = recipes
        self.customGraphPresets = customGraphPresets
        self.cameraSettings = cameraSettings
        self.exportSettings = exportSettings
    }

    public mutating func registerAsset(_ asset: MediaAsset) {
        assets[asset.id] = asset
        updatedAt = Date()
    }

    public mutating func registerRecipe(_ recipe: BakeRecipe) {
        recipes[recipe.id] = recipe
        updatedAt = Date()
    }
}
