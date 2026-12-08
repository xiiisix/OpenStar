import Foundation
import Metal
@preconcurrency import AVFoundation
@preconcurrency import CoreMedia
@preconcurrency import CoreVideo
import OpenStarCore

/// Custom `AVVideoCompositionInstructionProtocol` binding an `AVMutableVideoComposition`
/// time span directly to an OpenStar `MultiLayerComposition` and its source video track mapping.
public final class OpenStarVideoCompositionInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    public let timeRange: CMTimeRange
    public let enablePostProcessing: Bool = false
    public let containsTweening: Bool = true
    public let requiredSourceTrackIDs: [NSValue]?
    public let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    public let composition: MultiLayerComposition
    public let canvas: CanvasSettings
    public let trackToLayerID: [CMPersistentTrackID: LayerID]
    public let staticLayerTextures: [LayerID: any MTLTexture]
    public let gyroSample: GyroParallaxSample?

    public init(
        timeRange: CMTimeRange,
        composition: MultiLayerComposition,
        canvas: CanvasSettings,
        trackToLayerID: [CMPersistentTrackID: LayerID],
        staticLayerTextures: [LayerID: any MTLTexture] = [:],
        gyroSample: GyroParallaxSample? = nil
    ) {
        self.timeRange = timeRange
        self.composition = composition
        self.canvas = canvas
        self.trackToLayerID = trackToLayerID
        self.staticLayerTextures = staticLayerTextures
        self.gyroSample = gyroSample
        self.requiredSourceTrackIDs = trackToLayerID.keys.map { NSNumber(value: $0) }
        super.init()
    }
}

/// Zero-copy `AVVideoCompositing` implementation shared by real-time `AVPlayerItem` playback
/// and hardware `AVAssetExportSession` / `AVAssetReader` baking pipelines.
public final class OpenStarVideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    public var sourcePixelBufferAttributes: [String: any Sendable]? {
        [
            kCVPixelBufferPixelFormatTypeKey as String: [
                kCVPixelFormatType_32BGRA,
                kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            ],
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: any Sendable]
        ]
    }

    public var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: any Sendable]
        ]
    }

    private let renderQueue = DispatchQueue(label: "org.openstar.metal.videocompositor", qos: .userInteractive)
    private let lock = NSLock()
    private var renderContext: AVVideoCompositionRenderContext?
    private var cancelEpoch: UInt64 = 0

    private let deviceContext: MetalDeviceContext?
    private let textureCache: MetalTextureCache?
    private let compositorEngine: MetalCompositorEngine?
    private let initializationError: (any Error)?

    public override init() {
        do {
            let ctx = try MetalDeviceContext()
            let cache = try MetalTextureCache(device: ctx.device)
            self.deviceContext = ctx
            self.textureCache = cache
            self.compositorEngine = MetalCompositorEngine(context: ctx)
            self.initializationError = nil
        } catch {
            self.deviceContext = nil
            self.textureCache = nil
            self.compositorEngine = nil
            self.initializationError = error
        }
        super.init()
    }

    public func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {
        lock.lock()
        renderContext = newRenderContext
        lock.unlock()
    }

    public func cancelAllPendingVideoCompositionRequests() {
        lock.lock()
        cancelEpoch &+= 1
        lock.unlock()
    }

    public func startRequest(_ asyncVideoCompositionRequest: AVAsynchronousVideoCompositionRequest) {
        lock.lock()
        let currentContext = renderContext
        let requestEpoch = cancelEpoch
        lock.unlock()

        renderQueue.async { [weak self] in
            guard let self else { return }

            self.lock.lock()
            let cancelled = self.cancelEpoch != requestEpoch
            self.lock.unlock()
            if cancelled {
                asyncVideoCompositionRequest.finishCancelledRequest()
                return
            }

            if let initError = self.initializationError {
                asyncVideoCompositionRequest.finish(with: initError)
                return
            }

            guard let deviceContext = self.deviceContext,
                  let textureCache = self.textureCache,
                  let engine = self.compositorEngine else {
                asyncVideoCompositionRequest.finish(with: OpenStarMetalError.noMetalDevice)
                return
            }

            guard let instruction = asyncVideoCompositionRequest.videoCompositionInstruction as? OpenStarVideoCompositionInstruction else {
                asyncVideoCompositionRequest.finish(with: OpenStarMetalError.renderEncoderCreationFailed)
                return
            }

            guard let outputPixelBuffer = currentContext?.newPixelBuffer()
                ?? asyncVideoCompositionRequest.renderContext.newPixelBuffer() else {
                asyncVideoCompositionRequest.finish(with: OpenStarMetalError.textureCreationFailed(width: 0, height: 0))
                return
            }

            guard let commandBuffer = deviceContext.commandQueue.makeCommandBuffer() else {
                asyncVideoCompositionRequest.finish(with: OpenStarMetalError.commandQueueCreationFailed)
                return
            }

            do {
                var pinnedRefs: [ZeroCopyTextureRef] = []
                var layerTextures = instruction.staticLayerTextures
                var primaryTexture: (any MTLTexture)?

                for (trackID, layerID) in instruction.trackToLayerID {
                    guard let srcBuffer = asyncVideoCompositionRequest.sourceFrame(byTrackID: trackID) else {
                        continue
                    }
                    let pixelFormat = CVPixelBufferGetPixelFormatType(srcBuffer)
                    if pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
                        pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange {
                        let planes = try textureCache.makeNV12Textures(from: srcBuffer)
                        pinnedRefs.append(planes.y)
                        pinnedRefs.append(planes.cbCr)
                        let rgbaTarget = try textureCache.makeRenderTarget(
                            width: CVPixelBufferGetWidth(srcBuffer),
                            height: CVPixelBufferGetHeight(srcBuffer)
                        )
                        try engine.convertNV12ToBGRA(
                            yTexture: planes.y.texture,
                            cbCrTexture: planes.cbCr.texture,
                            isFullRange: pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                            output: rgbaTarget,
                            commandBuffer: commandBuffer
                        )
                        layerTextures[layerID] = rgbaTarget
                        if primaryTexture == nil { primaryTexture = rgbaTarget }
                    } else {
                        let bgraRef = try textureCache.makeTexture(from: srcBuffer, pixelFormat: .bgra8Unorm)
                        pinnedRefs.append(bgraRef)
                        layerTextures[layerID] = bgraRef.texture
                        if primaryTexture == nil { primaryTexture = bgraRef.texture }
                    }
                }

                let outputRef = try textureCache.makeTexture(from: outputPixelBuffer, pixelFormat: .bgra8Unorm)
                pinnedRefs.append(outputRef)

                let mediaTime = MediaTime(asyncVideoCompositionRequest.compositionTime)
                let sources = LayerTextureSource(
                    texturesByLayerID: layerTextures,
                    primaryMediaTexture: primaryTexture
                )

                try engine.render(
                    composition: instruction.composition,
                    canvas: instruction.canvas,
                    at: mediaTime,
                    sources: sources,
                    gyroSample: instruction.gyroSample,
                    targetTexture: outputRef.texture,
                    commandBuffer: commandBuffer
                )

                let keepAlive = pinnedRefs
                commandBuffer.addCompletedHandler { _ in
                    _ = keepAlive.count
                    asyncVideoCompositionRequest.finish(withComposedVideoFrame: outputPixelBuffer)
                }
                commandBuffer.commit()
            } catch {
                asyncVideoCompositionRequest.finish(with: error)
            }
        }
    }
}
