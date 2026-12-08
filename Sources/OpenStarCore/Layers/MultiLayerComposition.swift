import Foundation

/// Container for up to 16+ simultaneous composited layers with 3D perspective camera FOV,
/// parenting hierarchy, masks, track mattes, and motion tracking bindings.
public struct MultiLayerComposition: Sendable, Codable, Hashable {
    public static let recommendedMaxLayers: Int = 16

    public var id: UUID
    public var name: String
    public var duration: MediaTime
    /// 3D perspective camera field of view (`15°...120°`).
    public var cameraFOVDegrees: AnimatableProperty<Double>
    public var layers: [Layer]
    public var motionTracks: [MotionTrackData]

    public init(
        id: UUID = UUID(),
        name: String = "Multi-Layer",
        duration: MediaTime = MediaTime(seconds: 5.0),
        cameraFOVDegrees: AnimatableProperty<Double> = AnimatableProperty(baseValue: 55.0),
        layers: [Layer] = [],
        motionTracks: [MotionTrackData] = []
    ) {
        self.id = id
        self.name = name
        self.duration = duration
        self.cameraFOVDegrees = cameraFOVDegrees
        self.layers = layers
        self.motionTracks = motionTracks
    }

    public var sortedLayersBottomToTop: [Layer] {
        layers.sorted { $0.zIndex < $1.zIndex }
    }

    public func layer(id: LayerID) -> Layer? {
        layers.first { $0.id == id }
    }

    /// Returns any layers participating in a parenting cycle, or an empty array when acyclic.
    public func detectParentCycle() -> [LayerID] {
        let lookup = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })
        var state: [LayerID: Int] = [:] // 0 = unvisited, 1 = visiting, 2 = visited

        for layer in layers {
            if state[layer.id, default: 0] != 0 { continue }
            var current: LayerID? = layer.id
            var trail: [LayerID] = []
            while let nodeID = current {
                let s = state[nodeID, default: 0]
                if s == 1 {
                    if let cycleStart = trail.firstIndex(of: nodeID) {
                        return Array(trail[cycleStart...])
                    }
                    return [nodeID]
                }
                if s == 2 { break }
                state[nodeID] = 1
                trail.append(nodeID)
                current = lookup[nodeID]?.parentLayerID
            }
            for visitedID in trail {
                state[visitedID] = 2
            }
        }
        return []
    }

    public func hasParentCycle() -> Bool {
        !detectParentCycle().isEmpty
    }

    /// Ordered ancestry from root parent down to `layerID` (returns `nil` if a cycle is encountered).
    public func ancestryChain(for layerID: LayerID) -> [Layer]? {
        let lookup = Dictionary(uniqueKeysWithValues: layers.map { ($0.id, $0) })
        var chain: [Layer] = []
        var visited: Set<LayerID> = []
        var cursor: LayerID? = layerID

        while let id = cursor {
            guard visited.insert(id).inserted else { return nil }
            guard let layer = lookup[id] else { break }
            chain.append(layer)
            cursor = layer.parentLayerID
        }
        return chain.reversed()
    }
}
