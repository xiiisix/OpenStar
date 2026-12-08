import Foundation

public enum TrackMatteMode: String, Sendable, Codable, Hashable, CaseIterable {
    case none
    case alpha
    case alphaInverted
    case luma
    case lumaInverted
}

/// Configures a layer to inherit alpha or luminance transparency from the matte layer above it.
public struct TrackMatteSpec: Sendable, Codable, Hashable {
    public static let none = TrackMatteSpec(mode: .none, sourceLayerID: nil)

    public var mode: TrackMatteMode
    public var sourceLayerID: LayerID?

    public init(mode: TrackMatteMode = .none, sourceLayerID: LayerID? = nil) {
        self.mode = mode
        self.sourceLayerID = sourceLayerID
    }
}
