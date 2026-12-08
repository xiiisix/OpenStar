import Foundation

public enum MediaAssetKind: String, Sendable, Codable, Hashable, CaseIterable {
    case video
    case photo
    case audio
    case font
    case lut3D
    case bakedClip
}

/// Registered project media asset referenced by ID from timeline clips, multi-layer compositions, and DAG nodes.
public struct MediaAsset: Sendable, Codable, Hashable {
    public var id: AssetID
    public var kind: MediaAssetKind
    /// Relative path inside the `.openstar` project container or user media sandbox.
    public var relativePath: String
    public var originalFilename: String
    public var pixelSize: PixelSize?
    public var duration: MediaTime?
    public var frameRate: FrameRate?
    public var hasAlpha: Bool
    public var sha256Hex: String?
    public var createdAt: Date

    public init(
        id: AssetID = AssetID(),
        kind: MediaAssetKind,
        relativePath: String,
        originalFilename: String,
        pixelSize: PixelSize? = nil,
        duration: MediaTime? = nil,
        frameRate: FrameRate? = nil,
        hasAlpha: Bool = false,
        sha256Hex: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.relativePath = relativePath
        self.originalFilename = originalFilename
        self.pixelSize = pixelSize
        self.duration = duration
        self.frameRate = frameRate
        self.hasAlpha = hasAlpha
        self.sha256Hex = sha256Hex
        self.createdAt = createdAt
    }
}
