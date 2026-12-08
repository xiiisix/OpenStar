import Foundation

/// Phantom-typed UUID wrapper providing compile-time safety across entity IDs
/// while encoding cleanly as a single UUID string in `.openstar` JSON.
public struct EntityID<Tag>: Sendable, Codable, Hashable, CustomStringConvertible {
    public let rawValue: UUID

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public init?(uuidString: String) {
        guard let uuid = UUID(uuidString: uuidString) else { return nil }
        self.rawValue = uuid
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let uuidString = try container.decode(String.self)
        guard let uuid = UUID(uuidString: uuidString) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid UUID string '\(uuidString)' for \(Tag.self)."
            )
        }
        self.rawValue = uuid
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue.uuidString)
    }

    public var description: String {
        rawValue.uuidString
    }
}

public enum ProjectTag: Sendable {}
public enum AssetTag: Sendable {}
public enum TrackTag: Sendable {}
public enum ClipTag: Sendable {}
public enum RecipeTag: Sendable {}
public enum RecipeNodeTag: Sendable {}
public enum LayerTag: Sendable {}
public enum EffectInstanceTag: Sendable {}
public enum KeyframeTag: Sendable {}
public enum MaskTag: Sendable {}
public enum TrackMatteTag: Sendable {}
public enum MotionTrackTag: Sendable {}
public enum AudioTrackTag: Sendable {}
public enum AudioClipTag: Sendable {}
public enum AudioEffectTag: Sendable {}
public enum BeatMarkerTag: Sendable {}
public enum GraphPresetTag: Sendable {}
public enum PaintStrokeTag: Sendable {}
public enum ModifierTag: Sendable {}
public enum TimelineSectionTag: Sendable {}
public enum TextAnimatorTag: Sendable {}

public typealias ProjectID = EntityID<ProjectTag>
public typealias AssetID = EntityID<AssetTag>
public typealias TrackID = EntityID<TrackTag>
public typealias ClipID = EntityID<ClipTag>
public typealias RecipeID = EntityID<RecipeTag>
public typealias RecipeNodeID = EntityID<RecipeNodeTag>
public typealias LayerID = EntityID<LayerTag>
public typealias EffectInstanceID = EntityID<EffectInstanceTag>
public typealias KeyframeID = EntityID<KeyframeTag>
public typealias MaskID = EntityID<MaskTag>
public typealias TrackMatteID = EntityID<TrackMatteTag>
public typealias MotionTrackID = EntityID<MotionTrackTag>
public typealias AudioTrackID = EntityID<AudioTrackTag>
public typealias AudioClipID = EntityID<AudioClipTag>
public typealias AudioEffectID = EntityID<AudioEffectTag>
public typealias BeatMarkerID = EntityID<BeatMarkerTag>
public typealias GraphPresetID = EntityID<GraphPresetTag>
public typealias PaintStrokeID = EntityID<PaintStrokeTag>
public typealias ModifierID = EntityID<ModifierTag>
public typealias TimelineSectionID = EntityID<TimelineSectionTag>
public typealias TextAnimatorID = EntityID<TextAnimatorTag>
