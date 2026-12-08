import Foundation

public enum BeatMarkerSource: String, Sendable, Codable, Hashable {
    case manualTap
    case transientAuto
    case downbeatGrid
}

/// Timeline beat marker used for magnetic snapping, Auto-Split on Beat, and camera auto-stop sections.
public struct BeatMarker: Sendable, Codable, Hashable {
    public var id: BeatMarkerID
    public var time: MediaTime
    public var label: String?
    public var source: BeatMarkerSource
    /// Normalized transient confidence/strength (`0.0...1.0`).
    public var strength: Double
    public var colorHex: String?

    public init(
        id: BeatMarkerID = BeatMarkerID(),
        time: MediaTime,
        label: String? = nil,
        source: BeatMarkerSource = .manualTap,
        strength: Double = 1.0,
        colorHex: String? = nil
    ) {
        self.id = id
        self.time = time
        self.label = label
        self.source = source
        self.strength = min(max(strength, 0.0), 1.0)
        self.colorHex = colorHex
    }
}
