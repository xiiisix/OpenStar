import Foundation
@preconcurrency import CoreVideo
@preconcurrency import Vision
import Metal
import OpenStarCore
import OpenStarMetal

public enum OpticalFlowQuality: String, Sendable, Codable, Hashable, CaseIterable {
    case previewLow
    case playbackMedium
    case exportHigh
    case exportVeryHigh

    public var visionAccuracy: VNGenerateOpticalFlowRequest.ComputationAccuracy {
        switch self {
        case .previewLow: return .low
        case .playbackMedium: return .medium
        case .exportHigh: return .high
        case .exportVeryHigh: return .veryHigh
        }
    }
}

private struct FlowCacheKey: Hashable, Sendable {
    let clipID: ClipID
    let frameAIndex: Int64
    let frameBIndex: Int64
    let quality: OpticalFlowQuality
}

private final class FlowPairEntry: @unchecked Sendable {
    let forward: CVPixelBuffer
    let backward: CVPixelBuffer

    init(forward: CVPixelBuffer, backward: CVPixelBuffer) {
        self.forward = forward
        self.backward = backward
    }
}

/// GPU-accelerated frame interpolation supporting `.nearest`, `.frameBlend`, and bidirectional
/// `VNGenerateOpticalFlowRequest` occlusion-aware warping with a thread-safe LRU flow cache.
public final class OpticalFlowInterpolator: @unchecked Sendable {
    public let deviceContext: MetalDeviceContext
    public let textureCache: MetalTextureCache
    public let maxCacheEntries: Int

    private let frameBlendPipeline: any MTLComputePipelineState
    private let opticalFlowPipeline: any MTLComputePipelineState

    private let cacheLock = NSLock()
    private var flowCache: [FlowCacheKey: FlowPairEntry] = [:]
    private var lruKeys: [FlowCacheKey] = []

    public init(
        deviceContext: MetalDeviceContext,
        textureCache: MetalTextureCache? = nil,
        maxCacheEntries: Int = 24
    ) throws {
        let library = try MotionShaderLibraryLoader.loadLibrary(for: deviceContext.device)

        guard let blendFn = library.makeFunction(name: "openstar_frameBlendKernel") else {
            throw OpenStarMotionError.shaderFunctionNotFound("openstar_frameBlendKernel")
        }
        guard let flowFn = library.makeFunction(name: "openstar_opticalFlowBidirectionalWarp") else {
            throw OpenStarMotionError.shaderFunctionNotFound("openstar_opticalFlowBidirectionalWarp")
        }

        do {
            self.frameBlendPipeline = try deviceContext.device.makeComputePipelineState(function: blendFn)
            self.opticalFlowPipeline = try deviceContext.device.makeComputePipelineState(function: flowFn)
        } catch {
            throw OpenStarMotionError.pipelineCreationFailed(error.localizedDescription)
        }

        self.deviceContext = deviceContext
        self.textureCache = try textureCache ?? MetalTextureCache(device: deviceContext.device)
        self.maxCacheEntries = max(1, maxCacheEntries)
    }

    public func clearCache() {
        cacheLock.lock()
        flowCache.removeAll()
        lruKeys.removeAll()
        cacheLock.unlock()
    }

    public var cachedEntryCount: Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return flowCache.count
    }

    /// Computes bidirectional (`A -> B` and `B -> A`) optical flow buffers via Apple Vision.
    public func computeBidirectionalFlow(
        frameA: CVPixelBuffer,
        frameB: CVPixelBuffer,
        quality: OpticalFlowQuality = .playbackMedium
    ) throws -> (forward: CVPixelBuffer, backward: CVPixelBuffer) {
        let forwardFlow = try runVisionOpticalFlow(
            from: frameA,
            to: frameB,
            quality: quality
        )
        let backwardFlow = try runVisionOpticalFlow(
            from: frameB,
            to: frameA,
            quality: quality
        )
        return (forwardFlow, backwardFlow)
    }

    /// Interpolates between two `CVPixelBuffer` frames on GPU using `.nearest`, `.frameBlend`, or `.opticalFlow`.
    public func interpolatePixelBuffers(
        clipID: ClipID,
        frameA: CVPixelBuffer,
        frameAIndex: Int64,
        frameB: CVPixelBuffer,
        frameBIndex: Int64,
        alpha: Float,
        mode: FrameInterpolationMode,
        quality: OpticalFlowQuality = .playbackMedium,
        flowSignY: Float = 1.0,
        output: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let clampedAlpha = min(max(alpha, 0.0), 1.0)
        let refA = try textureCache.makeTexture(from: frameA, pixelFormat: .bgra8Unorm)

        if mode == .nearest || frameAIndex == frameBIndex || clampedAlpha < 0.01 {
            let sourceTex = (clampedAlpha >= 0.5 && frameAIndex != frameBIndex)
                ? try textureCache.makeTexture(from: frameB, pixelFormat: .bgra8Unorm)
                : refA
            try blitCopy(from: sourceTex.texture, to: output, commandBuffer: commandBuffer)
            let pinned = [refA, sourceTex]
            commandBuffer.addCompletedHandler { _ in _ = pinned }
            return
        }

        let refB = try textureCache.makeTexture(from: frameB, pixelFormat: .bgra8Unorm)

        if mode == .frameBlend {
            try interpolateTextures(
                frameA: refA.texture,
                frameB: refB.texture,
                flowForward: nil,
                flowBackward: nil,
                alpha: clampedAlpha,
                mode: .frameBlend,
                flowSignY: flowSignY,
                output: output,
                commandBuffer: commandBuffer
            )
            let pinned = [refA, refB]
            commandBuffer.addCompletedHandler { _ in _ = pinned }
            return
        }

        let key = FlowCacheKey(
            clipID: clipID,
            frameAIndex: frameAIndex,
            frameBIndex: frameBIndex,
            quality: quality
        )
        let entry = try fetchOrComputeFlowPair(key: key, frameA: frameA, frameB: frameB, quality: quality)
        let fwdRef = try textureCache.makeTexture(from: entry.forward, pixelFormat: .rg32Float)
        let bwdRef = try textureCache.makeTexture(from: entry.backward, pixelFormat: .rg32Float)

        try interpolateTextures(
            frameA: refA.texture,
            frameB: refB.texture,
            flowForward: fwdRef.texture,
            flowBackward: bwdRef.texture,
            alpha: clampedAlpha,
            mode: .opticalFlow,
            flowSignY: flowSignY,
            output: output,
            commandBuffer: commandBuffer
        )
        let pinned = [refA, refB, fwdRef, bwdRef]
        commandBuffer.addCompletedHandler { _ in _ = pinned }
    }

    /// Direct GPU texture interpolation (also ideal for deterministic synthetic optical-flow tests).
    public func interpolateTextures(
        frameA: any MTLTexture,
        frameB: any MTLTexture,
        flowForward: (any MTLTexture)?,
        flowBackward: (any MTLTexture)?,
        alpha: Float,
        mode: FrameInterpolationMode,
        flowSignY: Float = 1.0,
        occlusionThreshold: Float = 2.5,
        output: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let clampedAlpha = min(max(alpha, 0.0), 1.0)
        if mode == .nearest {
            try blitCopy(
                from: clampedAlpha < 0.5 ? frameA : frameB,
                to: output,
                commandBuffer: commandBuffer
            )
            return
        }

        guard let compute = commandBuffer.makeComputeCommandEncoder() else {
            throw OpenStarMotionError.pipelineCreationFailed("Failed to create MTLComputeCommandEncoder.")
        }

        if mode == .frameBlend || flowForward == nil {
            var u = FrameBlendUniforms(alpha: clampedAlpha)
            compute.setComputePipelineState(frameBlendPipeline)
            compute.setTexture(frameA, index: 0)
            compute.setTexture(frameB, index: 1)
            compute.setTexture(output, index: 2)
            compute.setBytes(&u, length: MemoryLayout<FrameBlendUniforms>.stride, index: 0)
            dispatch2D(pipeline: frameBlendPipeline, width: output.width, height: output.height, encoder: compute)
            compute.endEncoding()
            return
        }

        let fwdTex = flowForward ?? frameA
        var u = OpticalFlowWarpUniforms()
        u.alpha = clampedAlpha
        u.flowScale = 1.0
        u.occlusionThreshold = occlusionThreshold
        u.hasBackwardFlow = (flowBackward != nil) ? 1 : 0
        u.invTextureSize = SIMD2<Float>(
            1.0 / Float(max(1, output.width)),
            1.0 / Float(max(1, output.height))
        )
        u.flowSignY = flowSignY

        compute.setComputePipelineState(opticalFlowPipeline)
        compute.setTexture(frameA, index: 0)
        compute.setTexture(frameB, index: 1)
        compute.setTexture(fwdTex, index: 2)
        compute.setTexture(flowBackward ?? fwdTex, index: 3)
        compute.setTexture(output, index: 4)
        compute.setSamplerState(deviceContext.linearClampSampler, index: 0)
        compute.setBytes(&u, length: MemoryLayout<OpticalFlowWarpUniforms>.stride, index: 0)
        dispatch2D(pipeline: opticalFlowPipeline, width: output.width, height: output.height, encoder: compute)
        compute.endEncoding()
    }

    // MARK: - Helpers

    private func fetchOrComputeFlowPair(
        key: FlowCacheKey,
        frameA: CVPixelBuffer,
        frameB: CVPixelBuffer,
        quality: OpticalFlowQuality
    ) throws -> FlowPairEntry {
        cacheLock.lock()
        if let hit = flowCache[key] {
            lruKeys.removeAll { $0 == key }
            lruKeys.append(key)
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let pair = try computeBidirectionalFlow(frameA: frameA, frameB: frameB, quality: quality)
        let entry = FlowPairEntry(forward: pair.forward, backward: pair.backward)

        cacheLock.lock()
        flowCache[key] = entry
        lruKeys.removeAll { $0 == key }
        lruKeys.append(key)
        while lruKeys.count > maxCacheEntries {
            let evicted = lruKeys.removeFirst()
            flowCache.removeValue(forKey: evicted)
        }
        cacheLock.unlock()
        return entry
    }

    private func runVisionOpticalFlow(
        from sourceBuffer: CVPixelBuffer,
        to targetBuffer: CVPixelBuffer,
        quality: OpticalFlowQuality
    ) throws -> CVPixelBuffer {
        let request = VNGenerateOpticalFlowRequest(targetedCVPixelBuffer: targetBuffer, options: [:])
        request.computationAccuracy = quality.visionAccuracy
        request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float

        let handler = VNImageRequestHandler(cvPixelBuffer: sourceBuffer, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw OpenStarMotionError.opticalFlowComputationFailed(error.localizedDescription)
        }

        guard let observation = request.results?.first as? VNPixelBufferObservation else {
            throw OpenStarMotionError.opticalFlowComputationFailed("Missing VNPixelBufferObservation.")
        }
        return observation.pixelBuffer
    }

    private func dispatch2D(
        pipeline: any MTLComputePipelineState,
        width: Int,
        height: Int,
        encoder: any MTLComputeCommandEncoder
    ) {
        let w = max(1, pipeline.threadExecutionWidth)
        let h = max(1, pipeline.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let groups = MTLSize(
            width: (max(1, width) + w - 1) / w,
            height: (max(1, height) + h - 1) / h,
            depth: 1
        )
        encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threadsPerGroup)
    }

    private func blitCopy(
        from source: any MTLTexture,
        to destination: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw OpenStarMotionError.pipelineCreationFailed("Failed to create MTLBlitCommandEncoder.")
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
