import Foundation
import Metal
import simd
import OpenStarCore

/// Per-frame texture bindings provided to `MetalCompositorEngine`.
public struct LayerTextureSource: @unchecked Sendable {
    public var texturesByLayerID: [LayerID: any MTLTexture]
    public var premultipliedLayerIDs: Set<LayerID>
    public var primaryMediaTexture: (any MTLTexture)?
    public var externalMaskTextures: [MaskID: any MTLTexture]

    public init(
        texturesByLayerID: [LayerID: any MTLTexture] = [:],
        premultipliedLayerIDs: Set<LayerID> = [],
        primaryMediaTexture: (any MTLTexture)? = nil,
        externalMaskTextures: [MaskID: any MTLTexture] = [:]
    ) {
        self.texturesByLayerID = texturesByLayerID
        self.premultipliedLayerIDs = premultipliedLayerIDs
        self.primaryMediaTexture = primaryMediaTexture
        self.externalMaskTextures = externalMaskTextures
    }
}

private struct CompositorTextureReleaseBox: @unchecked Sendable {
    let textures: [any MTLTexture]
}

/// Thread-safe checkout/return pool of intermediate render-target textures so concurrent
/// GPU frames never collide or allocate needlessly.
private final class ScratchTexturePool: @unchecked Sendable {
    private struct Key: Hashable {
        let width: Int
        let height: Int
        let pixelFormat: MTLPixelFormat
    }

    private let lock = NSLock()
    private var available: [Key: [any MTLTexture]] = [:]

    func acquire(
        device: any MTLDevice,
        width: Int,
        height: Int,
        pixelFormat: MTLPixelFormat
    ) throws -> any MTLTexture {
        let key = Key(width: width, height: height, pixelFormat: pixelFormat)
        lock.lock()
        if var bucket = available[key], let reused = bucket.popLast() {
            available[key] = bucket
            lock.unlock()
            return reused
        }
        lock.unlock()

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: max(1, width),
            height: max(1, height),
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        desc.storageMode = .private
        guard let texture = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }
        return texture
    }

    func release(_ textures: [any MTLTexture]) {
        guard !textures.isEmpty else { return }
        lock.lock()
        for tex in textures {
            let key = Key(width: tex.width, height: tex.height, pixelFormat: tex.pixelFormat)
            var bucket = available[key, default: []]
            if bucket.count < 8 {
                bucket.append(tex)
                available[key] = bucket
            }
        }
        lock.unlock()
    }
}

/// Zero-copy Metal multi-layer compositor executing background fill, procedural generators,
/// 2.5D/3D perspective transforms, parent/null hierarchies, Chroma/Luma keying,
/// 24 W3C blend modes, and adjustment layers.
public final class MetalCompositorEngine: @unchecked Sendable {
    public let context: MetalDeviceContext
    public let evaluator: PropertyEvaluator
    public let effectRenderHook: (any EffectRenderHook)?
    public let maskRenderHook: (any MaskAndMatteRenderHook)?
    public let overlayRenderHook: (any OverlayLayerRenderHook)?
    private let texturePool = ScratchTexturePool()

    public init(
        context: MetalDeviceContext,
        evaluator: PropertyEvaluator = PropertyEvaluator(),
        effectRenderHook: (any EffectRenderHook)? = nil,
        maskRenderHook: (any MaskAndMatteRenderHook)? = nil,
        overlayRenderHook: (any OverlayLayerRenderHook)? = nil
    ) {
        self.context = context
        self.evaluator = evaluator
        self.effectRenderHook = effectRenderHook
        self.maskRenderHook = maskRenderHook
        self.overlayRenderHook = overlayRenderHook
    }

    public func render(
        composition: MultiLayerComposition,
        canvas: CanvasSettings,
        at time: MediaTime,
        sources: LayerTextureSource,
        gyroSample: GyroParallaxSample? = nil,
        targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let width = max(1, targetTexture.width)
        let height = max(1, targetTexture.height)
        let format = targetTexture.pixelFormat
        let viewportAspect = Float(width) / Float(height)

        var borrowedTextures: [any MTLTexture] = []
        func borrow(
            w: Int = width,
            h: Int = height,
            fmt: MTLPixelFormat = format
        ) throws -> any MTLTexture {
            let tex = try texturePool.acquire(device: context.device, width: w, height: h, pixelFormat: fmt)
            borrowedTextures.append(tex)
            return tex
        }

        var pingA = try borrow()
        var pingB = try borrow()
        let layerScratch = try borrow()
        let generatorScratch = try borrow()
        let fxScratchA = try borrow()
        let fxScratchB = try borrow()

        // 1. Render background fill into pingA
        let fallbackMedia = sources.primaryMediaTexture ?? sources.texturesByLayerID.values.first
        try encodeBackgroundPass(
            fill: canvas.backgroundFill,
            viewportAspect: viewportAspect,
            primaryMediaTexture: fallbackMedia,
            into: pingA,
            commandBuffer: commandBuffer
        )

        // Precompute camera view-projection matrix
        let cameraFOV = evaluator.evaluate(composition.cameraFOVDegrees, at: time)
        let camera = PerspectiveCamera(fovDegrees: cameraFOV)
        let viewProj = camera.viewProjectionMatrix(aspectRatio: viewportAspect)

        // Build per-layer aspect lookup
        var layerAspectByID: [LayerID: Float] = [:]
        for layer in composition.layers {
            if let tex = sources.texturesByLayerID[layer.id], tex.height > 0 {
                layerAspectByID[layer.id] = Float(tex.width) / Float(tex.height)
            } else {
                layerAspectByID[layer.id] = viewportAspect
            }
        }

        // Helper to resolve, FX-process, mask, and 3D-project a single visual layer into `projectedOut`
        func renderProjectedLayer(
            _ layer: Layer,
            transformData: (worldMatrix: simd_float4x4, effectiveOpacity: Float, anchorPoint: SIMD2<Float>),
            into projectedOut: any MTLTexture
        ) throws -> Bool {
            let rawLayerTexture: any MTLTexture
            let isPremultipliedInput: Bool

            if case .generator(let spec) = layer.kind {
                try encodeGeneratorPass(
                    spec: spec,
                    time: time,
                    aspectRatio: viewportAspect,
                    into: generatorScratch,
                    commandBuffer: commandBuffer
                )
                rawLayerTexture = generatorScratch
                isPremultipliedInput = true
            } else if let boundTexture = sources.texturesByLayerID[layer.id] {
                rawLayerTexture = boundTexture
                isPremultipliedInput = sources.premultipliedLayerIDs.contains(layer.id)
            } else if case .text3D(let textSpec) = layer.kind, let overlayHook = overlayRenderHook {
                let textTex = try borrow(w: width, h: height, fmt: format)
                try overlayHook.renderTypography(
                    spec: textSpec,
                    time: time,
                    frameRate: canvas.frameRate,
                    targetTexture: textTex,
                    commandBuffer: commandBuffer
                )
                rawLayerTexture = textTex
                isPremultipliedInput = true
            } else if case .neonPaint(let paintSpec) = layer.kind, let overlayHook = overlayRenderHook {
                let paintTex = try borrow(w: width, h: height, fmt: format)
                try overlayHook.renderNeonPaint(
                    spec: paintSpec,
                    time: time,
                    frameRate: canvas.frameRate,
                    targetTexture: paintTex,
                    commandBuffer: commandBuffer
                )
                rawLayerTexture = paintTex
                isPremultipliedInput = true
            } else {
                return false
            }

            let postFXTexture: any MTLTexture
            if let hook = effectRenderHook, !layer.effects.isEmpty {
                postFXTexture = try applyEffectStack(
                    layer.effects,
                    hook: hook,
                    initialInput: rawLayerTexture,
                    scratchA: fxScratchA,
                    scratchB: fxScratchB,
                    time: time,
                    sources: sources,
                    commandBuffer: commandBuffer
                )
            } else {
                postFXTexture = rawLayerTexture
            }

            var projectionInput = postFXTexture
            var effectivePremultiplied = isPremultipliedInput
            if let maskHook = maskRenderHook, layer.masks.contains(where: \.isEnabled) {
                let maskedTex = try borrow(
                    w: max(1, postFXTexture.width),
                    h: max(1, postFXTexture.height),
                    fmt: postFXTexture.pixelFormat
                )
                try maskHook.applyLayerMasks(
                    for: layer,
                    input: postFXTexture,
                    output: maskedTex,
                    time: time,
                    commandBuffer: commandBuffer,
                    auxiliaryMaskTextures: sources.externalMaskTextures
                )
                projectionInput = maskedTex
                effectivePremultiplied = true
            }

            let layerAspect = layerAspectByID[layer.id] ?? viewportAspect
            let halfExtent = TransformMath3D.layerHalfExtent(layerAspect: layerAspect, viewportAspect: viewportAspect)
            let mvp = simd_mul(viewProj, transformData.worldMatrix)
            let crop = evaluator.evaluate(layer.crop, at: time)
            let cropVec = SIMD4<Float>(Float(crop.left), Float(crop.top), Float(crop.right), Float(crop.bottom))

            var vUniforms = LayerVertexUniforms(
                mvpMatrix: mvp,
                cropRect: cropVec,
                halfExtent: halfExtent,
                layerAspect: layerAspect,
                viewportAspect: viewportAspect
            )
            var fUniforms = makeLayerFragmentUniforms(
                for: layer,
                cropVec: cropVec,
                effectiveOpacity: transformData.effectiveOpacity,
                isPremultipliedInput: effectivePremultiplied,
                at: time
            )

            try encodeLayerProjectionPass(
                sourceTex: projectionInput,
                vertexUniforms: &vUniforms,
                fragmentUniforms: &fUniforms,
                into: projectedOut,
                commandBuffer: commandBuffer
            )
            return true
        }

        // Pre-render Track Matte source layers (including hidden matte layers) if referenced
        var projectedMatteTextures: [LayerID: any MTLTexture] = [:]
        if maskRenderHook != nil {
            let matteSourceIDs = Set(
                composition.layers.compactMap { layer -> LayerID? in
                    guard layer.trackMatte.mode != .none else { return nil }
                    return layer.trackMatte.sourceLayerID
                }
            )
            for matteLayer in composition.layers where matteSourceIDs.contains(matteLayer.id) {
                guard matteLayer.timeRange.contains(time) else { continue }
                if case .nullController = matteLayer.kind { continue }
                if case .adjustment = matteLayer.kind { continue }

                let matteTransform = TransformMath3D.worldTransform(
                    for: matteLayer.id,
                    in: composition,
                    at: time,
                    layerAspectByID: layerAspectByID,
                    viewportAspect: viewportAspect,
                    gyroSample: gyroSample,
                    evaluator: evaluator
                )
                let matteOut = try borrow()
                if try renderProjectedLayer(matteLayer, transformData: matteTransform, into: matteOut) {
                    projectedMatteTextures[matteLayer.id] = matteOut
                }
            }
        }

        // 2. Composite layers bottom-to-top
        for layer in composition.sortedLayersBottomToTop {
            guard layer.isVisible, layer.timeRange.contains(time) else { continue }
            if case .nullController = layer.kind { continue }

            let transformData = TransformMath3D.worldTransform(
                for: layer.id,
                in: composition,
                at: time,
                layerAspectByID: layerAspectByID,
                viewportAspect: viewportAspect,
                gyroSample: gyroSample,
                evaluator: evaluator
            )
            guard transformData.effectiveOpacity > 0.0001 else { continue }

            if case .adjustment = layer.kind {
                guard let hook = effectRenderHook, !layer.effects.isEmpty else { continue }
                let adjusted = try applyEffectStack(
                    layer.effects,
                    hook: hook,
                    initialInput: pingA,
                    scratchA: fxScratchA,
                    scratchB: fxScratchB,
                    time: time,
                    sources: sources,
                    commandBuffer: commandBuffer
                )
                try encodeBlendPass(
                    dstTex: pingA,
                    srcTex: adjusted,
                    blendMode: layer.blendMode,
                    opacity: transformData.effectiveOpacity,
                    dissolveSeed: Float(time.seconds),
                    into: pingB,
                    commandBuffer: commandBuffer
                )
                swap(&pingA, &pingB)
                continue
            }

            guard try renderProjectedLayer(layer, transformData: transformData, into: layerScratch) else {
                continue
            }

            let blendSourceTex: any MTLTexture
            if let maskHook = maskRenderHook,
               layer.trackMatte.mode != .none,
               let matteID = layer.trackMatte.sourceLayerID,
               let matteTex = projectedMatteTextures[matteID] {
                try maskHook.applyTrackMatte(
                    spec: layer.trackMatte,
                    layerTexture: layerScratch,
                    matteTexture: matteTex,
                    output: fxScratchA,
                    commandBuffer: commandBuffer
                )
                blendSourceTex = fxScratchA
            } else {
                blendSourceTex = layerScratch
            }

            // Composite projected/matted layer over pingA into pingB with selected blend mode
            try encodeBlendPass(
                dstTex: pingA,
                srcTex: blendSourceTex,
                blendMode: layer.blendMode,
                opacity: 1.0, // effectiveOpacity already applied in layerFragment
                dissolveSeed: Float(time.seconds) + Float(layer.zIndex) * 1.37,
                into: pingB,
                commandBuffer: commandBuffer
            )
            swap(&pingA, &pingB)
        }

        // Return all borrowed scratch/mask/matte textures once the GPU finishes executing this command buffer
        let pool = texturePool
        let releaseBox = CompositorTextureReleaseBox(textures: borrowedTextures)
        commandBuffer.addCompletedHandler { _ in
            pool.release(releaseBox.textures)
        }

        // 3. Blit final pingA into targetTexture
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        blit.copy(
            from: pingA,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: targetTexture,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
    }

    public func convertNV12ToBGRA(
        yTexture: any MTLTexture,
        cbCrTexture: any MTLTexture,
        isFullRange: Bool,
        output: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        guard let compute = commandBuffer.makeComputeCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        var uniforms = NV12ConversionUniforms(isFullRange: isFullRange)
        compute.setComputePipelineState(context.nv12ComputePipelineState)
        compute.setTexture(yTexture, index: 0)
        compute.setTexture(cbCrTexture, index: 1)
        compute.setTexture(output, index: 2)
        compute.setBytes(&uniforms, length: MemoryLayout<NV12ConversionUniforms>.stride, index: 0)

        let w = context.nv12ComputePipelineState.threadExecutionWidth
        let h = max(1, context.nv12ComputePipelineState.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadgroups = MTLSize(
            width: (output.width + w - 1) / w,
            height: (output.height + h - 1) / h,
            depth: 1
        )
        compute.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        compute.endEncoding()
    }

    // MARK: - Private Pass Encoders

    private func encodeBackgroundPass(
        fill: BackgroundFill,
        viewportAspect: Float,
        primaryMediaTexture: (any MTLTexture)?,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        var u = BackgroundUniforms()
        u.viewportAspect = viewportAspect

        switch fill {
        case .transparentAlpha:
            u.mode = 0
        case .solidColor(let color):
            u.mode = 1
            u.solidColor = color.simd4
        case .gradient(let spec):
            u.mode = 2
            u.gradientKind = Self.gradientKindIndex(spec.kind)
            u.angleRadians = Float(spec.angleDegrees) * (.pi / 180.0)
            u.gradientCenter = SIMD2<Float>(Float(spec.center.x), Float(spec.center.y))
            let stops = Array(spec.stops.prefix(8))
            u.stopCount = UInt32(stops.count)
            for (idx, stop) in stops.enumerated() {
                u.setStop(index: idx, color: stop.color, position: stop.position)
            }
        case .checkerboard:
            u.mode = 3
            u.checkerSize = 24.0
        case .blurredMirrorFill(let blurRadius):
            if primaryMediaTexture != nil {
                u.mode = 4
                u.blurRadius = Float(max(1.0, blurRadius))
            } else {
                u.mode = 1
                u.solidColor = SIMD4<Float>(0, 0, 0, 1)
            }
        }

        let pass = makeClearRenderPassDescriptor(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        encoder.setRenderPipelineState(context.backgroundPipelineState)
        encoder.setFragmentBytes(&u, length: MemoryLayout<BackgroundUniforms>.stride, index: 0)
        encoder.setFragmentTexture(primaryMediaTexture ?? target, index: 0)
        encoder.setFragmentSamplerState(context.linearMirroredSampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeGeneratorPass(
        spec: GeneratorSpec,
        time: MediaTime,
        aspectRatio: Float,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        var u = GeneratorUniforms()
        u.aspectRatio = aspectRatio

        switch spec {
        case .solidColor(let color):
            u.generatorKind = 0
            u.colorA = color.simd4
        case .gradient(let grad):
            u.generatorKind = 1
            u.gradientKind = Self.gradientKindIndex(grad.kind)
            u.angleRadians = Float(grad.angleDegrees) * (.pi / 180.0)
            u.center = SIMD2<Float>(Float(grad.center.x), Float(grad.center.y))
            u.colorA = grad.stops.first?.color.simd4 ?? ColorRGBA.neonViolet.simd4
            u.colorB = grad.stops.last?.color.simd4 ?? ColorRGBA.neonCyan.simd4
        case .shape(let kind, let fillColor, let strokeColor, let strokeWidth):
            u.generatorKind = 2
            u.colorA = fillColor.simd4
            u.strokeColor = (strokeColor ?? .clear).simd4
            u.strokeWidth = Float(strokeWidth)
            switch kind {
            case .circle:
                u.shapeKind = 0
            case .roundedRectangle(let radius):
                u.shapeKind = 1
                u.paramA = Float(radius)
            case .star(let points, let innerRatio):
                u.shapeKind = 2
                u.paramA = Float(points)
                u.paramB = Float(innerRatio)
            case .heart:
                u.shapeKind = 3
            case .triangle:
                u.shapeKind = 4
            case .polygon(let sides):
                u.shapeKind = 5
                u.paramA = Float(sides)
            case .linearWipe:
                u.shapeKind = 6
                u.paramA = 0.5
            case .radialClockWipe:
                u.shapeKind = 7
                u.paramA = 0.5
            }
        case .fractalNoise(let scale, let octaves, let evolution, let colorA, let colorB):
            u.generatorKind = 3
            u.octaves = UInt32(min(max(octaves, 1), 8))
            u.paramB = Float(evaluator.evaluate(scale, at: time))
            u.evolution = Float(evaluator.evaluate(evolution, at: time))
            u.colorA = colorA.simd4
            u.colorB = colorB.simd4
        }

        let pass = makeClearRenderPassDescriptor(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        encoder.setRenderPipelineState(context.generatorPipelineState)
        encoder.setFragmentBytes(&u, length: MemoryLayout<GeneratorUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeLayerProjectionPass(
        sourceTex: any MTLTexture,
        vertexUniforms: inout LayerVertexUniforms,
        fragmentUniforms: inout LayerFragmentUniforms,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let pass = makeClearRenderPassDescriptor(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        encoder.setRenderPipelineState(context.layerPipelineState)
        encoder.setVertexBytes(&vertexUniforms, length: MemoryLayout<LayerVertexUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&fragmentUniforms, length: MemoryLayout<LayerFragmentUniforms>.stride, index: 0)
        encoder.setFragmentTexture(sourceTex, index: 0)
        encoder.setFragmentSamplerState(context.linearClampSampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeBlendPass(
        dstTex: any MTLTexture,
        srcTex: any MTLTexture,
        blendMode: BlendMode,
        opacity: Float,
        dissolveSeed: Float,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        var u = BlendCompositeUniforms(
            blendModeIndex: blendMode.metalIndex,
            opacity: opacity,
            dissolveSeed: dissolveSeed
        )
        let pass = makeClearRenderPassDescriptor(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        encoder.setRenderPipelineState(context.blendPipelineState)
        encoder.setFragmentBytes(&u, length: MemoryLayout<BlendCompositeUniforms>.stride, index: 0)
        encoder.setFragmentTexture(dstTex, index: 0)
        encoder.setFragmentTexture(srcTex, index: 1)
        encoder.setFragmentSamplerState(context.linearClampSampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func applyEffectStack(
        _ effects: [EffectInstance],
        hook: any EffectRenderHook,
        initialInput: any MTLTexture,
        scratchA: any MTLTexture,
        scratchB: any MTLTexture,
        time: MediaTime,
        sources: LayerTextureSource,
        commandBuffer: any MTLCommandBuffer
    ) throws -> any MTLTexture {
        var currentInput = initialInput
        var writeToA = true
        for effect in effects where effect.isEnabled {
            let output = writeToA ? scratchA : scratchB
            var aux: [String: any MTLTexture] = [:]
            for (slot, layerID) in effect.auxiliaryLayerBindings {
                if let tex = sources.texturesByLayerID[layerID] {
                    aux[slot] = tex
                }
            }
            try hook.apply(
                effect: effect,
                input: currentInput,
                output: output,
                time: time,
                commandBuffer: commandBuffer,
                auxiliaryTextures: aux
            )
            currentInput = output
            writeToA.toggle()
        }
        return currentInput
    }

    private func makeLayerFragmentUniforms(
        for layer: Layer,
        cropVec: SIMD4<Float>,
        effectiveOpacity: Float,
        isPremultipliedInput: Bool,
        at time: MediaTime
    ) -> LayerFragmentUniforms {
        var uniforms = LayerFragmentUniforms(
            cropRect: cropVec,
            opacity: effectiveOpacity,
            keyMode: 0,
            invertLuma: 0,
            inputIsPremultiplied: isPremultipliedInput ? 1 : 0
        )

        if layer.blendMode == .chromaKey || layer.chromaKey != nil {
            let cfg = layer.chromaKey ?? ChromaKeyConfig()
            uniforms.keyMode = 1
            uniforms.keyColor = cfg.keyColor.simd4
            uniforms.keyParams = SIMD4<Float>(
                Float(evaluator.evaluate(cfg.similarity, at: time)),
                Float(evaluator.evaluate(cfg.smoothness, at: time)),
                Float(evaluator.evaluate(cfg.spillSuppression, at: time)),
                Float(evaluator.evaluate(cfg.edgeFeather, at: time))
            )
        } else if layer.blendMode == .lumaKey || layer.lumaKey != nil {
            let cfg = layer.lumaKey ?? LumaKeyConfig()
            uniforms.keyMode = 2
            uniforms.invertLuma = cfg.invert ? 1 : 0
            uniforms.keyParams = SIMD4<Float>(
                Float(evaluator.evaluate(cfg.threshold, at: time)),
                Float(evaluator.evaluate(cfg.tolerance, at: time)),
                Float(evaluator.evaluate(cfg.softness, at: time)),
                0.0
            )
        }
        return uniforms
    }

    private func makeClearRenderPassDescriptor(target: any MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        return pass
    }

    private static func gradientKindIndex(_ kind: GradientKind) -> UInt32 {
        switch kind {
        case .linear: return 0
        case .radial: return 1
        case .angular: return 2
        }
    }
}
