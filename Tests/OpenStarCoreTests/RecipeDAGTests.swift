import XCTest
@testable import OpenStarCore

final class RecipeDAGTests: XCTestCase {
    func testTopologicalSortAndUnbakeReEffect() throws {
        let asset = MediaAsset(
            kind: .video,
            relativePath: "Media/source.mov",
            originalFilename: "source.mov",
            duration: MediaTime(seconds: 6.0)
        )
        let srcNode = RecipeNode(
            label: "Source",
            kind: .mediaSource(
                assetID: asset.id,
                sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 5.0)),
                slipOffset: .zero
            )
        )
        let trimNode = RecipeNode(
            label: "Trim & Slip",
            kind: .trimSlipTransform(
                inputNodeID: srcNode.id,
                trimRange: MediaTimeRange(start: MediaTime(seconds: 0.5), duration: MediaTime(seconds: 3.0)),
                slipOffset: .zero,
                transform: Transform3D(),
                crop: .zero
            )
        )
        let fxShake = EffectCatalog.makeInstance(of: .cameraShake)
        let fxGlow = EffectCatalog.makeInstance(of: .dualKawaseGlow)
        let fxNode = RecipeNode(
            label: "Shake + Glow",
            kind: .effectChain(inputNodeID: trimNode.id, effects: [fxShake, fxGlow])
        )
        let timeNode = RecipeNode(
            label: "Velocity 2x",
            kind: .timeRemap(
                inputNodeID: fxNode.id,
                velocityCurve: VelocityCurve(points: [VelocityControlPoint(time: .zero, speedMultiplier: 2.0)])
            )
        )

        let recipe = BakeRecipe(
            name: "Effect Stack",
            outputNodeID: timeNode.id,
            nodes: [
                srcNode.id: srcNode,
                trimNode.id: trimNode,
                fxNode.id: fxNode,
                timeNode.id: timeNode
            ],
            bakeState: .fresh
        )

        try DAGValidator.validate(recipe: recipe, assets: [asset.id: asset])
        let order = try DAGValidator.topologicalOrder(for: recipe)
        XCTAssertEqual(order, [srcNode.id, trimNode.id, fxNode.id, timeNode.id])

        let unbakedFX = try DAGValidator.unbakeForReEffect(recipe: recipe)
        XCTAssertEqual(unbakedFX.effectChainNodeID, fxNode.id)
        XCTAssertEqual(unbakedFX.upstreamInputNodeID, trimNode.id)
        XCTAssertEqual(unbakedFX.effects.count, 2)
    }

    func testCycleDetectionThrowsError() {
        let nodeAID = RecipeNodeID()
        let nodeBID = RecipeNodeID()
        let nodeA = RecipeNode(id: nodeAID, label: "A", kind: .reversePingPong(inputNodeID: nodeBID, mode: .reverse, loops: 1))
        let nodeB = RecipeNode(id: nodeBID, label: "B", kind: .freezeFrame(inputNodeID: nodeAID, spec: FreezeFrameSpec(holdSourceTime: .zero, holdDuration: MediaTime(seconds: 1.0))))

        let cyclicRecipe = BakeRecipe(
            name: "Cyclic",
            outputNodeID: nodeAID,
            nodes: [nodeAID: nodeA, nodeBID: nodeB]
        )

        XCTAssertThrowsError(try DAGValidator.topologicalOrder(for: cyclicRecipe)) { error in
            guard case .dagCycleDetected(let recipeID, let involved) = error as? OpenStarError else {
                return XCTFail("Expected dagCycleDetected, got \(error)")
            }
            XCTAssertEqual(recipeID, cyclicRecipe.id)
            XCTAssertFalse(involved.isEmpty)
        }
    }

    func testDanglingNodeReferenceAndMissingAssetValidation() {
        let missingNodeID = RecipeNodeID()
        let fxNode = RecipeNode(
            label: "Dangling FX",
            kind: .effectChain(inputNodeID: missingNodeID, effects: [])
        )
        let danglingRecipe = BakeRecipe(
            name: "Dangling",
            outputNodeID: fxNode.id,
            nodes: [fxNode.id: fxNode]
        )

        XCTAssertThrowsError(try DAGValidator.validate(recipe: danglingRecipe, assets: [:])) { error in
            XCTAssertEqual(
                error as? OpenStarError,
                .dagDanglingNodeReference(recipeID: danglingRecipe.id, fromNodeID: fxNode.id, missingTargetID: missingNodeID)
            )
        }

        let missingAssetID = AssetID()
        let srcNode = RecipeNode(
            label: "Missing Asset Src",
            kind: .mediaSource(assetID: missingAssetID, sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 1.0)), slipOffset: .zero)
        )
        let missingAssetRecipe = BakeRecipe(
            name: "Missing Asset",
            outputNodeID: srcNode.id,
            nodes: [srcNode.id: srcNode]
        )

        XCTAssertThrowsError(try DAGValidator.validate(recipe: missingAssetRecipe, assets: [:])) { error in
            guard case .missingAssetReference(let id, _) = error as? OpenStarError else {
                return XCTFail("Expected missingAssetReference, got \(error)")
            }
            XCTAssertEqual(id, missingAssetID)
        }
    }

    func testMultiLayerParentCycleRejectedAndUnbakeMultiLayerWorks() throws {
        let layer1ID = LayerID()
        let layer2ID = LayerID()
        let cyclicComp = MultiLayerComposition(
            layers: [
                Layer(id: layer1ID, name: "L1", kind: .nullController, parentLayerID: layer2ID),
                Layer(id: layer2ID, name: "L2", kind: .nullController, parentLayerID: layer1ID)
            ]
        )
        let cyclicNode = RecipeNode(label: "Bad Comp", kind: .multiLayerComposite(composition: cyclicComp))
        let badRecipe = BakeRecipe(name: "Bad", outputNodeID: cyclicNode.id, nodes: [cyclicNode.id: cyclicNode])

        XCTAssertThrowsError(try DAGValidator.validate(recipe: badRecipe, assets: [:])) { error in
            guard case .multiLayerParentCycle(let ids) = error as? OpenStarError else {
                return XCTFail("Expected multiLayerParentCycle, got \(error)")
            }
            XCTAssertEqual(Set(ids), [layer1ID, layer2ID])
        }

        let validComp = MultiLayerComposition(
            name: "Good Comp",
            layers: [
                Layer(id: layer1ID, name: "Parent", kind: .nullController),
                Layer(id: layer2ID, name: "Child", kind: .liveCamera, parentLayerID: layer1ID)
            ]
        )
        let validNode = RecipeNode(label: "Good Comp", kind: .multiLayerComposite(composition: validComp))
        let goodRecipe = BakeRecipe(name: "Good", outputNodeID: validNode.id, nodes: [validNode.id: validNode])
        try DAGValidator.validate(recipe: goodRecipe, assets: [:])

        let unbakedML = try DAGValidator.unbakeForReEditMultiLayer(recipe: goodRecipe)
        XCTAssertEqual(unbakedML.composition.layers.count, 2)
    }

    func testReplaceContentHotSwapPreservesKeyframesAndMarksRecipesStale() throws {
        let oldAsset = MediaAsset(kind: .video, relativePath: "Media/old.mov", originalFilename: "old.mov")
        let newAsset = MediaAsset(kind: .video, relativePath: "Media/new.mov", originalFilename: "new.mov")
        let bakedAsset1 = MediaAsset(kind: .bakedClip, relativePath: "Baked/b1.mov", originalFilename: "b1.mov")
        let bakedAsset2 = MediaAsset(kind: .bakedClip, relativePath: "Baked/b2.mov", originalFilename: "b2.mov")

        var project = OpenStarProject()
        project.registerAsset(oldAsset)
        project.registerAsset(newAsset)
        project.registerAsset(bakedAsset1)
        project.registerAsset(bakedAsset2)

        // Upstream recipe #1: Multi-Layer referencing oldAsset with custom keyframes + mask
        let keyframedLayer = Layer(
            name: "HotSwap Target",
            kind: .video(assetID: oldAsset.id, sourceOffset: MediaTime(seconds: 0.25)),
            transform: Transform3D(
                scaleX: AnimatableProperty(
                    baseValue: 1.0,
                    keyframes: [
                        Keyframe(time: .zero, value: 1.0, easingOut: .cubicBezier(CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: 1.0))),
                        Keyframe(time: MediaTime(seconds: 1.0), value: 1.8)
                    ]
                )
            ),
            masks: [LayerMask(name: "Circle", kind: .shape(ShapeMaskConfig(kind: .circle)))],
            effects: [EffectCatalog.makeInstance(of: .rgbSplitChromatic)]
        )
        let mlComp = MultiLayerComposition(layers: [keyframedLayer])
        let mlNode = RecipeNode(label: "ML", kind: .multiLayerComposite(composition: mlComp))
        let upstreamRecipe = BakeRecipe(
            name: "Upstream Bake",
            outputNodeID: mlNode.id,
            nodes: [mlNode.id: mlNode],
            bakedAssetID: bakedAsset1.id,
            bakeState: .fresh
        )

        // Downstream recursive recipe #2: proxies upstream recipe + applies Glitch
        let proxyNode = RecipeNode(label: "Proxy", kind: .bakedProxy(sourceRecipeID: upstreamRecipe.id, bakedAssetID: bakedAsset1.id))
        let glitchNode = RecipeNode(label: "Glitch Stack", kind: .effectChain(inputNodeID: proxyNode.id, effects: [EffectCatalog.makeInstance(of: .digitalGlitchDatamosh)]))
        let downstreamRecipe = BakeRecipe(
            name: "Downstream Recursive Bake",
            outputNodeID: glitchNode.id,
            nodes: [proxyNode.id: proxyNode, glitchNode.id: glitchNode],
            bakedAssetID: bakedAsset2.id,
            bakeState: .fresh
        )

        project.registerRecipe(upstreamRecipe)
        project.registerRecipe(downstreamRecipe)

        let clip = TimelineClip(
            name: "Stacked Clip",
            sourceAssetID: oldAsset.id,
            bakedAssetID: bakedAsset2.id,
            recipeID: downstreamRecipe.id,
            bakeState: .fresh,
            sourceRange: MediaTimeRange(start: .zero, duration: MediaTime(seconds: 3.0))
        )
        project.timeline.clips = [clip]

        let invalidated = try DAGValidator.replaceContent(
            in: &project,
            clipID: clip.id,
            oldAssetID: oldAsset.id,
            newAssetID: newAsset.id
        )

        XCTAssertEqual(Set(invalidated), [upstreamRecipe.id, downstreamRecipe.id])
        XCTAssertEqual(project.timeline.clips[0].sourceAssetID, newAsset.id)
        XCTAssertEqual(project.timeline.clips[0].bakeState, .stale)
        XCTAssertEqual(project.recipes[upstreamRecipe.id]?.bakeState, .stale)
        XCTAssertEqual(project.recipes[downstreamRecipe.id]?.bakeState, .stale)

        // Verify keyframes, mask, and effect survived untouched inside unbaked MultiLayer!
        let unbaked = try DAGValidator.unbakeForReEditMultiLayer(recipe: project.recipes[upstreamRecipe.id]!)
        let swappedLayer = unbaked.composition.layers[0]
        XCTAssertEqual(swappedLayer.kind, .video(assetID: newAsset.id, sourceOffset: MediaTime(seconds: 0.25)))
        XCTAssertEqual(swappedLayer.transform.scaleX.keyframes.count, 2)
        XCTAssertEqual(swappedLayer.masks.count, 1)
        XCTAssertEqual(swappedLayer.effects.count, 1)
    }
}
