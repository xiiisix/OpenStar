import Foundation

/// Non-destructive Directed Acyclic Graph preserving the complete creation recipe of a baked clip.
/// Allows recursive stacking while retaining full Edit → Re-Effect, Re-Edit Multi-Layer, and Hot-Swap state.
public struct BakeRecipe: Sendable, Codable, Hashable {
    public var id: RecipeID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var outputNodeID: RecipeNodeID
    public var nodes: [RecipeNodeID: RecipeNode]
    public var bakedAssetID: AssetID?
    public var bakeState: BakeState
    public var sourceDigest: String?

    public init(
        id: RecipeID = RecipeID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        outputNodeID: RecipeNodeID,
        nodes: [RecipeNodeID: RecipeNode],
        bakedAssetID: AssetID? = nil,
        bakeState: BakeState = .unbaked,
        sourceDigest: String? = nil
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.outputNodeID = outputNodeID
        self.nodes = nodes
        self.bakedAssetID = bakedAssetID
        self.bakeState = bakeState
        self.sourceDigest = sourceDigest
    }

    public func node(id: RecipeNodeID) -> RecipeNode? {
        nodes[id]
    }
}
