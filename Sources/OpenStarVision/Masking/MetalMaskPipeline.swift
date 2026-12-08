import Foundation
import Metal
import simd
import OpenStarCore
import OpenStarMetal
import OpenStarMotion

private struct VisionTextureReleaseBox: @unchecked Sendable {
    let textures: [any MTLTexture]
}

private final class VisionScratchPool: @unchecked Sendable {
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
        let w = max(1, width)
        let h = max(1, height)
        let key = Key(width: w, height: h, pixelFormat: pixelFormat)

        lock.lock()
        if var bucket = available[key], let reused = bucket.popLast() {
            available[key] = bucket
            lock.unlock()
            return reused
        }
        lock.unlock()

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to allocate scratch texture (\(w)x\(h)).")
        }
        return tex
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

/// Complete GPU pipeline for Phase 6 layer masks (AI Rotoscope + neon outline, Shape SDFs,
/// animated Bezier Pen paths, Boolean combine modes) and upper-layer Track Mattes.
public final class MetalMaskPipeline: MaskAndMatteRenderHook, @unchecked Sendable {
    public let deviceContext: MetalDeviceContext
    public let library: any MTLLibrary
    public let propertyEvaluator: PropertyEvaluator
    public let bezierRasterizer: BezierMaskRasterizer

    private let shapePipeline: any MTLRenderPipelineState
    private let refinePipeline: any MTLRenderPipelineState
    private let combinePipeline: any MTLRenderPipelineState
    private let applyPipeline: any MTLRenderPipelineState
    private let trackMattePipeline: any MTLRenderPipelineState
    private let emptyFallbackMaskTex: any MTLTexture
    private let scratchPool = VisionScratchPool()

    public init(
        deviceContext: MetalDeviceContext,
        propertyEvaluator: PropertyEvaluator = PropertyEvaluator(easingEvaluator: PrecisionEasingEvaluator())
    ) throws {
        let lib = try VisionShaderLibraryLoader.loadLibrary(for: deviceContext.device)
        guard let vFn = lib.makeFunction(name: "openstar_visionFullscreenVertex") else {
            throw OpenStarVisionError.shaderFunctionNotFound("openstar_visionFullscreenVertex")
        }

        func makeFrag(_ name: String) throws -> any MTLRenderPipelineState {
            guard let fn = lib.makeFunction(name: name) else {
                throw OpenStarVisionError.shaderFunctionNotFound(name)
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vFn
            desc.fragmentFunction = fn
            desc.colorAttachments[0].pixelFormat = deviceContext.colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = false
            do {
                return try deviceContext.device.makeRenderPipelineState(descriptor: desc)
            } catch {
                throw OpenStarVisionError.pipelineCreationFailed("\(name): \(error.localizedDescription)")
            }
        }

        let r8Desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: 4,
            height: 4,
            mipmapped: false
        )
        r8Desc.usage = [.shaderRead]
        r8Desc.storageMode = .shared
        guard let fallbackTex = deviceContext.device.makeTexture(descriptor: r8Desc) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to allocate empty fallback mask texture.")
        }
        let zeros = [UInt8](repeating: 0, count: 16)
        fallbackTex.replace(
            region: MTLRegionMake2D(0, 0, 4, 4),
            mipmapLevel: 0,
            withBytes: zeros,
            bytesPerRow: 4
        )

        self.deviceContext = deviceContext
        self.library = lib
        self.propertyEvaluator = propertyEvaluator
        self.bezierRasterizer = BezierMaskRasterizer(device: deviceContext.device)
        self.shapePipeline = try makeFrag("openstar_shapeMaskSDF")
        self.refinePipeline = try makeFrag("openstar_maskChokeFeather")
        self.combinePipeline = try makeFrag("openstar_maskCombine")
        self.applyPipeline = try makeFrag("openstar_maskApplyToLayer")
        self.trackMattePipeline = try makeFrag("openstar_trackMatteComposite")
        self.emptyFallbackMaskTex = fallbackTex
    }

    // MARK: - MaskAndMatteRenderHook

    public func applyLayerMasks(
        for layer: Layer,
        input: any MTLTexture,
        output: any MTLTexture,
        time: MediaTime,
        commandBuffer: any MTLCommandBuffer,
        auxiliaryMaskTextures: [MaskID: any MTLTexture]
    ) throws {
        let enabledMasks = layer.masks.filter { mask in
            guard mask.isEnabled else { return false }
            if case .aiRotoscope(let cfg) = mask.kind {
                return cfg.isEnabled
            }
            return true
        }
        guard !enabledMasks.isEmpty else {
            try blitCopy(from: input, to: output, commandBuffer: commandBuffer)
            return
        }

        let w = max(1, output.width)
        let h = max(1, output.height)
        let fmt = deviceContext.colorPixelFormat
        let aspect = Float(w) / Float(h)
        let texelSize = SIMD2<Float>(1.0 / Float(w), 1.0 / Float(h))

        var borrowed: [any MTLTexture] = []
        var retainedShared: [any MTLTexture] = []
        func borrowScratch() throws -> any MTLTexture {
            let tex = try scratchPool.acquire(device: deviceContext.device, width: w, height: h, pixelFormat: fmt)
            borrowed.append(tex)
            return tex
        }

        let singleMaskTex = try borrowScratch()
        var accumA = try borrowScratch()
        var accumB = try borrowScratch()
        var hasNeonOverlay = false

        for (index, mask) in enabledMasks.enumerated() {
            switch mask.kind {
            case .shape(let cfg):
                try encodeShapeMaskPass(
                    config: cfg,
                    aspect: aspect,
                    time: time,
                    into: singleMaskTex,
                    commandBuffer: commandBuffer
                )

            case .bezierPen(let cfg):
                let snapshot = BezierPenPathEngine.interpolatePath(
                    cfg.path,
                    at: time,
                    evaluator: PrecisionEasingEvaluator()
                )
                let rasterized = try bezierRasterizer.rasterize(snapshot: snapshot, width: w, height: h)
                retainedShared.append(rasterized)

                let feather = Float(propertyEvaluator.evaluate(cfg.feather, at: time))
                let expansion = Float(propertyEvaluator.evaluate(cfg.expansion, at: time))
                var refine = MaskRefineUniforms()
                refine.texelSize = texelSize
                refine.choke = min(max(expansion * 2.0, -1.0), 1.0)
                refine.feather = max(0.0, feather)
                refine.inverted = cfg.inverted ? 1 : 0
                refine.neonOutlineEnabled = 0
                try encodeRefinePass(
                    rawMaskTex: rasterized,
                    uniforms: &refine,
                    into: singleMaskTex,
                    commandBuffer: commandBuffer
                )

            case .aiRotoscope(let cfg):
                guard cfg.isEnabled else { continue }
                let rawMaskTex = auxiliaryMaskTextures[mask.id] ?? emptyFallbackMaskTex
                let choke = Float(propertyEvaluator.evaluate(cfg.choke, at: time))
                let feather = Float(propertyEvaluator.evaluate(cfg.feather, at: time))
                let outlineWidth = Float(propertyEvaluator.evaluate(cfg.neonOutlineWidth, at: time))
                let outlineGlow = Float(propertyEvaluator.evaluate(cfg.neonOutlineGlowRadius, at: time))
                let outlineColor = propertyEvaluator.evaluate(cfg.neonOutlineColor, at: time).simd4

                if cfg.neonOutlineEnabled {
                    hasNeonOverlay = true
                }

                var refine = MaskRefineUniforms()
                refine.neonOutlineColor = outlineColor
                refine.texelSize = texelSize
                refine.choke = min(max(choke, -1.0), 1.0)
                refine.feather = max(0.0, feather)
                refine.neonOutlineWidth = outlineWidth
                refine.neonOutlineGlowRadius = outlineGlow
                refine.inverted = cfg.inverted ? 1 : 0
                refine.neonOutlineEnabled = cfg.neonOutlineEnabled ? 1 : 0
                try encodeRefinePass(
                    rawMaskTex: rawMaskTex,
                    uniforms: &refine,
                    into: singleMaskTex,
                    commandBuffer: commandBuffer
                )
            }

            let maskOpacity = Float(min(max(propertyEvaluator.evaluate(mask.opacity, at: time), 0.0), 1.0))
            let modeCode: UInt32 = switch mask.mode {
            case .add: 0
            case .subtract: 1
            case .intersect: 2
            case .difference: 3
            }
            var combine = MaskCombineUniforms(
                mode: modeCode,
                opacity: maskOpacity,
                isFirstMask: index == 0 ? 1 : 0
            )
            try encodeCombinePass(
                accumTex: accumA,
                newMaskTex: singleMaskTex,
                uniforms: &combine,
                into: accumB,
                commandBuffer: commandBuffer
            )
            swap(&accumA, &accumB)
        }

        var applyU = MaskApplyUniforms(neonIntensity: 1.0, hasNeonOverlay: hasNeonOverlay ? 1 : 0)
        try encodeApplyPass(
            layerTex: input,
            maskTex: accumA,
            uniforms: &applyU,
            into: output,
            commandBuffer: commandBuffer
        )

        let pool = scratchPool
        let releaseBox = VisionTextureReleaseBox(textures: borrowed)
        let retainedBox = VisionTextureReleaseBox(textures: retainedShared)
        commandBuffer.addCompletedHandler { _ in
            pool.release(releaseBox.textures)
            _ = retainedBox.textures
        }
    }

    public func applyTrackMatte(
        spec: TrackMatteSpec,
        layerTexture: any MTLTexture,
        matteTexture: any MTLTexture,
        output: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        guard spec.mode != .none else {
            try blitCopy(from: layerTexture, to: output, commandBuffer: commandBuffer)
            return
        }

        let modeCode: UInt32 = switch spec.mode {
        case .none: 0
        case .alpha: 1
        case .alphaInverted: 2
        case .luma: 3
        case .lumaInverted: 4
        }
        var u = TrackMatteUniforms(mode: modeCode)
        let pass = makeClearRenderPass(target: output)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to create MTLRenderCommandEncoder for track matte.")
        }
        encoder.setRenderPipelineState(trackMattePipeline)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        encoder.setFragmentTexture(layerTexture, index: 0)
        encoder.setFragmentTexture(matteTexture, index: 1)
        encoder.setFragmentBytes(&u, length: MemoryLayout<TrackMatteUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    // MARK: - Render Pass Encoders

    private func encodeShapeMaskPass(
        config: ShapeMaskConfig,
        aspect: Float,
        time: MediaTime,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let centerPt = propertyEvaluator.evaluate(config.center, at: time)
        let scaleVec = propertyEvaluator.evaluate(config.scale, at: time)
        let rotDeg = Float(propertyEvaluator.evaluate(config.rotationDegrees, at: time))
        let feather = Float(propertyEvaluator.evaluate(config.feather, at: time))
        let expansion = Float(propertyEvaluator.evaluate(config.expansion, at: time))
        let wipeProg = Float(propertyEvaluator.evaluate(config.wipeProgress, at: time))

        var u = ShapeMaskUniforms()
        u.center = SIMD2<Float>(Float(centerPt.x), Float(centerPt.y))
        u.scale = SIMD2<Float>(Float(scaleVec.x), Float(scaleVec.y))
        u.rotationRadians = rotDeg * (.pi / 180.0)
        u.feather = max(0.0, feather)
        u.expansion = expansion
        u.aspectRatio = aspect
        u.inverted = config.inverted ? 1 : 0

        switch config.kind {
        case .circle:
            u.shapeKind = 0
        case .roundedRectangle(let cornerRadius):
            u.shapeKind = 1
            u.paramA = Float(cornerRadius)
        case .star(let points, let innerRadiusRatio):
            u.shapeKind = 2
            u.paramA = Float(min(max(points, 3), 12))
            u.paramB = Float(min(max(innerRadiusRatio, 0.1), 0.9))
        case .heart:
            u.shapeKind = 3
        case .triangle:
            u.shapeKind = 4
        case .polygon(let sides):
            u.shapeKind = 5
            u.paramA = Float(min(max(sides, 3), 24))
        case .linearWipe:
            u.shapeKind = 6
            u.paramA = min(max(wipeProg, 0.0), 1.0)
        case .radialClockWipe:
            u.shapeKind = 7
            u.paramA = min(max(wipeProg, 0.0), 1.0)
        }

        let pass = makeClearRenderPass(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to create shape mask encoder.")
        }
        encoder.setRenderPipelineState(shapePipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<ShapeMaskUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeRefinePass(
        rawMaskTex: any MTLTexture,
        uniforms: inout MaskRefineUniforms,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let pass = makeClearRenderPass(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to create mask refine encoder.")
        }
        encoder.setRenderPipelineState(refinePipeline)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        encoder.setFragmentTexture(rawMaskTex, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MaskRefineUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeCombinePass(
        accumTex: any MTLTexture,
        newMaskTex: any MTLTexture,
        uniforms: inout MaskCombineUniforms,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let pass = makeClearRenderPass(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to create mask combine encoder.")
        }
        encoder.setRenderPipelineState(combinePipeline)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        encoder.setFragmentTexture(accumTex, index: 0)
        encoder.setFragmentTexture(newMaskTex, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MaskCombineUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeApplyPass(
        layerTex: any MTLTexture,
        maskTex: any MTLTexture,
        uniforms: inout MaskApplyUniforms,
        into target: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let pass = makeClearRenderPass(target: target)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to create mask apply encoder.")
        }
        encoder.setRenderPipelineState(applyPipeline)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        encoder.setFragmentTexture(layerTex, index: 0)
        encoder.setFragmentTexture(maskTex, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MaskApplyUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func makeClearRenderPass(target: any MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        return pass
    }

    private func blitCopy(
        from source: any MTLTexture,
        to destination: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw OpenStarVisionError.pipelineCreationFailed("Failed to create MTLBlitCommandEncoder.")
        }
        let w = min(source.width, destination.width)
        let h = min(source.height, destination.height)
        blit.copy(
            from: source,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: w, height: h, depth: 1),
            to: destination,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
    }
}
