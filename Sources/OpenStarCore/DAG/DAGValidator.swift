import Foundation

/// Result of unbaking a recipe for Video Star's `Edit -> Re-Effect` workflow.
public struct UnbakedEffectContext: Sendable, Equatable {
    public var recipeID: RecipeID
    public var effectChainNodeID: RecipeNodeID
    public var upstreamInputNodeID: RecipeNodeID
    public var effects: [EffectInstance]

    public init(
        recipeID: RecipeID,
        effectChainNodeID: RecipeNodeID,
        upstreamInputNodeID: RecipeNodeID,
        effects: [EffectInstance]
    ) {
        self.recipeID = recipeID
        self.effectChainNodeID = effectChainNodeID
        self.upstreamInputNodeID = upstreamInputNodeID
        self.effects = effects
    }
}

/// Result of unbaking a recipe for Video Star's `Edit -> Re-Edit Multi-Layer` workflow.
public struct UnbakedMultiLayerContext: Sendable, Equatable {
    public var recipeID: RecipeID
    public var multiLayerNodeID: RecipeNodeID
    public var composition: MultiLayerComposition

    public init(
        recipeID: RecipeID,
        multiLayerNodeID: RecipeNodeID,
        composition: MultiLayerComposition
    ) {
        self.recipeID = recipeID
        self.multiLayerNodeID = multiLayerNodeID
        self.composition = composition
    }
}

/// Validation, topological sorting, Re-Effect unbaking, and Replace Content ("Hot-Swap")
/// operations for OpenStar's hybrid DAG.
public enum DAGValidator {
    /// Validates structural integrity of `recipe`: output node presence, no dangling references,
    /// no DAG cycles, no multi-layer parenting cycles, and valid asset references.
    public static func validate(recipe: BakeRecipe, assets: [AssetID: MediaAsset]) throws {
        guard recipe.nodes[recipe.outputNodeID] != nil else {
            throw OpenStarError.dagMissingOutputNode(recipeID: recipe.id, outputNodeID: recipe.outputNodeID)
        }

        for (nodeID, node) in recipe.nodes {
            for refID in node.referencedNodeIDs {
                guard recipe.nodes[refID] != nil else {
                    throw OpenStarError.dagDanglingNodeReference(
                        recipeID: recipe.id,
                        fromNodeID: nodeID,
                        missingTargetID: refID
                    )
                }
            }
            for assetID in node.kind.referencedAssetIDs {
                guard assets[assetID] != nil else {
                    throw OpenStarError.missingAssetReference(
                        assetID: assetID,
                        context: "recipe '\(recipe.name)' node '\(node.label)'"
                    )
                }
            }
            if case .multiLayerComposite(let composition) = node.kind {
                let cycle = composition.detectParentCycle()
                if !cycle.isEmpty {
                    throw OpenStarError.multiLayerParentCycle(layerIDs: cycle)
                }
            }
        }

        _ = try topologicalOrder(for: recipe)
    }

    /// Returns nodes ordered from leaf sources up to `recipe.outputNodeID`,
    /// throwing `OpenStarError.dagCycleDetected` if any cycle exists.
    public static func topologicalOrder(for recipe: BakeRecipe) throws -> [RecipeNodeID] {
        guard recipe.nodes[recipe.outputNodeID] != nil else {
            throw OpenStarError.dagMissingOutputNode(recipeID: recipe.id, outputNodeID: recipe.outputNodeID)
        }

        var visitState: [RecipeNodeID: Int] = [:] // 0 = unvisited, 1 = visiting, 2 = visited
        var order: [RecipeNodeID] = []

        func dfs(_ nodeID: RecipeNodeID, stack: inout [RecipeNodeID]) throws {
            let state = visitState[nodeID, default: 0]
            if state == 2 { return }
            if state == 1 {
                let start = stack.firstIndex(of: nodeID) ?? 0
                throw OpenStarError.dagCycleDetected(
                    recipeID: recipe.id,
                    involvedNodeIDs: Array(stack[start...])
                )
            }
            guard let node = recipe.nodes[nodeID] else {
                throw OpenStarError.dagDanglingNodeReference(
                    recipeID: recipe.id,
                    fromNodeID: stack.last ?? nodeID,
                    missingTargetID: nodeID
                )
            }
            visitState[nodeID] = 1
            stack.append(nodeID)
            for depID in node.referencedNodeIDs {
                try dfs(depID, stack: &stack)
            }
            _ = stack.popLast()
            visitState[nodeID] = 2
            order.append(nodeID)
        }

        var stack: [RecipeNodeID] = []
        try dfs(recipe.outputNodeID, stack: &stack)

        // Also inspect disconnected subgraphs in `recipe.nodes` so hidden cycles never slip through.
        for nodeID in recipe.nodes.keys.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            if visitState[nodeID, default: 0] == 0 {
                try dfs(nodeID, stack: &stack)
            }
        }
        return order
    }

    /// Extracts the editable `EffectChain` node nearest the recipe output for `Edit -> Re-Effect`.
    public static func unbakeForReEffect(recipe: BakeRecipe) throws -> UnbakedEffectContext {
        let ordered = try topologicalOrder(for: recipe)
        for nodeID in ordered.reversed() {
            if let node = recipe.nodes[nodeID],
               case .effectChain(let inputNodeID, let effects) = node.kind {
                return UnbakedEffectContext(
                    recipeID: recipe.id,
                    effectChainNodeID: nodeID,
                    upstreamInputNodeID: inputNodeID,
                    effects: effects
                )
            }
        }
        throw OpenStarError.unbakeTargetNotFound(recipeID: recipe.id, expectedKind: "EffectChain")
    }

    /// Extracts the editable `MultiLayerComposition` node nearest the recipe output for `Edit -> Re-Edit Multi-Layer`.
    public static func unbakeForReEditMultiLayer(recipe: BakeRecipe) throws -> UnbakedMultiLayerContext {
        let ordered = try topologicalOrder(for: recipe)
        for nodeID in ordered.reversed() {
            if let node = recipe.nodes[nodeID],
               case .multiLayerComposite(let composition) = node.kind {
                return UnbakedMultiLayerContext(
                    recipeID: recipe.id,
                    multiLayerNodeID: nodeID,
                    composition: composition
                )
            }
        }
        throw OpenStarError.unbakeTargetNotFound(recipeID: recipe.id, expectedKind: "MultiLayerComposite")
    }

    /// Implements Video Star's **Replace Content ("Hot-Swap")**:
    /// Replaces `oldAssetID` with `newAssetID` inside the target clip and its backing recipe DAG
    /// (including recursive upstream baked proxy recipes) while preserving every keyframe, graph,
    /// mask, track matte, shader uniform, and audio sync. Marks affected recipes and clips `.stale`.
    @discardableResult
    public static func replaceContent(
        in project: inout OpenStarProject,
        clipID: ClipID,
        oldAssetID: AssetID,
        newAssetID: AssetID
    ) throws -> [RecipeID] {
        guard project.assets[newAssetID] != nil else {
            throw OpenStarError.missingAssetReference(assetID: newAssetID, context: "Replace Content target")
        }
        guard let clipIndex = project.timeline.clips.firstIndex(where: { $0.id == clipID }) else {
            throw OpenStarError.missingClip(clipID: clipID)
        }

        var modifiedRecipes: [RecipeID] = []
        var visitedRecipes: Set<RecipeID> = []

        func hotSwapRecipe(_ recipeID: RecipeID) throws -> Bool {
            guard visitedRecipes.insert(recipeID).inserted else { return false }
            guard var recipe = project.recipes[recipeID] else {
                throw OpenStarError.missingRecipe(recipeID: recipeID)
            }

            var didModify = false
            for nodeID in Array(recipe.nodes.keys) {
                guard var node = recipe.nodes[nodeID] else { continue }
                switch node.kind {
                case .mediaSource(let assetID, let range, let slip) where assetID == oldAssetID:
                    node.kind = .mediaSource(assetID: newAssetID, sourceRange: range, slipOffset: slip)
                    recipe.nodes[nodeID] = node
                    didModify = true

                case .cameraCapture(let assetID, let speed, let isStopMotion) where assetID == oldAssetID:
                    node.kind = .cameraCapture(assetID: newAssetID, captureSpeed: speed, isStopMotion: isStopMotion)
                    recipe.nodes[nodeID] = node
                    didModify = true

                case .multiLayerComposite(var composition):
                    var layerModified = false
                    for idx in composition.layers.indices {
                        switch composition.layers[idx].kind {
                        case .video(let assetID, let offset) where assetID == oldAssetID:
                            composition.layers[idx].kind = .video(assetID: newAssetID, sourceOffset: offset)
                            layerModified = true
                        case .photo(let assetID) where assetID == oldAssetID:
                            composition.layers[idx].kind = .photo(assetID: newAssetID)
                            layerModified = true
                        default:
                            break
                        }
                    }
                    if layerModified {
                        node.kind = .multiLayerComposite(composition: composition)
                        recipe.nodes[nodeID] = node
                        didModify = true
                    }

                case .bakedProxy(let upstreamRecipeID, _):
                    if try hotSwapRecipe(upstreamRecipeID) {
                        didModify = true
                    }

                default:
                    break
                }
            }

            if didModify {
                recipe.bakeState = .stale
                recipe.updatedAt = Date()
                project.recipes[recipeID] = recipe
                modifiedRecipes.append(recipeID)
            }
            return didModify
        }

        var clipDidChange = false
        if project.timeline.clips[clipIndex].sourceAssetID == oldAssetID {
            project.timeline.clips[clipIndex].sourceAssetID = newAssetID
            clipDidChange = true
        }

        if let recipeID = project.timeline.clips[clipIndex].recipeID {
            if try hotSwapRecipe(recipeID) {
                clipDidChange = true
            }
        }

        if clipDidChange && project.timeline.clips[clipIndex].bakeState == .fresh {
            project.timeline.clips[clipIndex].bakeState = .stale
        }

        // Propagate staleness to any timeline clip referencing a recipe invalidated above.
        if !modifiedRecipes.isEmpty {
            let dirtySet = Set(modifiedRecipes)
            for idx in project.timeline.clips.indices {
                if let rid = project.timeline.clips[idx].recipeID,
                   dirtySet.contains(rid),
                   project.timeline.clips[idx].bakeState == .fresh {
                    project.timeline.clips[idx].bakeState = .stale
                }
            }
        }

        project.updatedAt = Date()
        return modifiedRecipes
    }
}
