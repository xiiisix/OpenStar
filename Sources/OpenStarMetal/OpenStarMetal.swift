import Foundation
import Metal
import OpenStarCore

public enum OpenStarMetalError: Error, Sendable, LocalizedError {
    case noMetalDevice
    case commandQueueCreationFailed
    case shaderLibraryLoadFailed(String)
    case shaderFunctionNotFound(String)
    case pipelineCreationFailed(String)
    case textureCreationFailed(width: Int, height: Int)
    case textureCacheCreationFailed(Int32)
    case textureCacheBindingFailed(Int32)
    case renderEncoderCreationFailed

    public var errorDescription: String? {
        switch self {
        case .noMetalDevice:
            return "No Metal GPU device is available on this system."
        case .commandQueueCreationFailed:
            return "Failed to create MTLCommandQueue."
        case .shaderLibraryLoadFailed(let reason):
            return "Failed to load OpenStarMetal shader library: \(reason)"
        case .shaderFunctionNotFound(let name):
            return "Metal shader function '\(name)' was not found."
        case .pipelineCreationFailed(let reason):
            return "Failed to create Metal pipeline state: \(reason)"
        case .textureCreationFailed(let w, let h):
            return "Failed to allocate MTLTexture (\(w)x\(h))."
        case .textureCacheCreationFailed(let status):
            return "CVMetalTextureCacheCreate failed with CVReturn \(status)."
        case .textureCacheBindingFailed(let status):
            return "CVMetalTextureCacheCreateTextureFromImage failed with CVReturn \(status)."
        case .renderEncoderCreationFailed:
            return "Failed to create MTLRenderCommandEncoder or MTLComputeCommandEncoder."
        }
    }
}

/// Extension hook allowing Phases 3 & 4 (`OpenStarShaders`) to execute any of the 50
/// named effects directly inside `MetalCompositorEngine` without modifying compositor code.
public protocol EffectRenderHook: Sendable {
    func apply(
        effect: EffectInstance,
        input: any MTLTexture,
        output: any MTLTexture,
        time: MediaTime,
        commandBuffer: any MTLCommandBuffer,
        auxiliaryTextures: [String: any MTLTexture]
    ) throws
}

/// Extension hook allowing Phase 6 (`OpenStarVision`) to evaluate AI Rotoscope, Shape SDF,
/// Bezier Pen layer masks, and upper-layer Track Mattes directly inside `MetalCompositorEngine`.
public protocol MaskAndMatteRenderHook: Sendable {
    func applyLayerMasks(
        for layer: Layer,
        input: any MTLTexture,
        output: any MTLTexture,
        time: MediaTime,
        commandBuffer: any MTLCommandBuffer,
        auxiliaryMaskTextures: [MaskID: any MTLTexture]
    ) throws

    func applyTrackMatte(
        spec: TrackMatteSpec,
        layerTexture: any MTLTexture,
        matteTexture: any MTLTexture,
        output: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws
}

/// Extension hook allowing Phase 7 (`OpenStarAudio`) to rasterize `.text3D` and `.neonPaint`
/// layers into Metal textures directly inside `MetalCompositorEngine`.
public protocol OverlayLayerRenderHook: Sendable {
    func renderTypography(
        spec: TypographySpec,
        time: MediaTime,
        frameRate: FrameRate,
        targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws

    func renderNeonPaint(
        spec: NeonPaintSpec,
        time: MediaTime,
        frameRate: FrameRate,
        targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws
}

/// Thread-safe Metal GPU device, compiled shader pipelines, and sampler container.
public final class MetalDeviceContext: @unchecked Sendable {
    public let device: any MTLDevice
    public let commandQueue: any MTLCommandQueue
    public let library: any MTLLibrary
    public let colorPixelFormat: MTLPixelFormat

    public let backgroundPipelineState: any MTLRenderPipelineState
    public let generatorPipelineState: any MTLRenderPipelineState
    public let layerPipelineState: any MTLRenderPipelineState
    public let blendPipelineState: any MTLRenderPipelineState
    public let nv12ComputePipelineState: any MTLComputePipelineState

    public let linearClampSampler: any MTLSamplerState
    public let linearMirroredSampler: any MTLSamplerState
    public let nearestClampSampler: any MTLSamplerState

    public init(
        device customDevice: (any MTLDevice)? = nil,
        colorPixelFormat: MTLPixelFormat = .bgra8Unorm
    ) throws {
        guard let resolvedDevice = customDevice ?? MTLCreateSystemDefaultDevice() else {
            throw OpenStarMetalError.noMetalDevice
        }
        guard let queue = resolvedDevice.makeCommandQueue() else {
            throw OpenStarMetalError.commandQueueCreationFailed
        }

        let loadedLibrary = try ShaderLibraryLoader.loadLibrary(for: resolvedDevice)

        self.device = resolvedDevice
        self.commandQueue = queue
        self.library = loadedLibrary
        self.colorPixelFormat = colorPixelFormat

        self.backgroundPipelineState = try Self.makeRenderPipeline(
            device: resolvedDevice,
            library: loadedLibrary,
            vertexName: "openstar_fullscreenVertex",
            fragmentName: "openstar_backgroundFragment",
            pixelFormat: colorPixelFormat
        )
        self.generatorPipelineState = try Self.makeRenderPipeline(
            device: resolvedDevice,
            library: loadedLibrary,
            vertexName: "openstar_fullscreenVertex",
            fragmentName: "openstar_generatorFragment",
            pixelFormat: colorPixelFormat
        )
        self.layerPipelineState = try Self.makeRenderPipeline(
            device: resolvedDevice,
            library: loadedLibrary,
            vertexName: "openstar_layerVertex",
            fragmentName: "openstar_layerFragment",
            pixelFormat: colorPixelFormat
        )
        self.blendPipelineState = try Self.makeRenderPipeline(
            device: resolvedDevice,
            library: loadedLibrary,
            vertexName: "openstar_fullscreenVertex",
            fragmentName: "openstar_blendCompositeFragment",
            pixelFormat: colorPixelFormat
        )
        self.nv12ComputePipelineState = try Self.makeComputePipeline(
            device: resolvedDevice,
            library: loadedLibrary,
            kernelName: "openstar_nv12ToRGBAKernel"
        )

        self.linearClampSampler = try Self.makeSampler(
            device: resolvedDevice,
            filter: .linear,
            addressMode: .clampToEdge
        )
        self.linearMirroredSampler = try Self.makeSampler(
            device: resolvedDevice,
            filter: .linear,
            addressMode: .mirrorRepeat
        )
        self.nearestClampSampler = try Self.makeSampler(
            device: resolvedDevice,
            filter: .nearest,
            addressMode: .clampToEdge
        )
    }

    private static func makeRenderPipeline(
        device: any MTLDevice,
        library: any MTLLibrary,
        vertexName: String,
        fragmentName: String,
        pixelFormat: MTLPixelFormat
    ) throws -> any MTLRenderPipelineState {
        guard let vertexFn = library.makeFunction(name: vertexName) else {
            throw OpenStarMetalError.shaderFunctionNotFound(vertexName)
        }
        guard let fragmentFn = library.makeFunction(name: fragmentName) else {
            throw OpenStarMetalError.shaderFunctionNotFound(fragmentName)
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = pixelFormat
        desc.colorAttachments[0].isBlendingEnabled = false
        do {
            return try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            throw OpenStarMetalError.pipelineCreationFailed("\(vertexName)/\(fragmentName): \(error.localizedDescription)")
        }
    }

    private static func makeComputePipeline(
        device: any MTLDevice,
        library: any MTLLibrary,
        kernelName: String
    ) throws -> any MTLComputePipelineState {
        guard let kernelFn = library.makeFunction(name: kernelName) else {
            throw OpenStarMetalError.shaderFunctionNotFound(kernelName)
        }
        do {
            return try device.makeComputePipelineState(function: kernelFn)
        } catch {
            throw OpenStarMetalError.pipelineCreationFailed("\(kernelName): \(error.localizedDescription)")
        }
    }

    private static func makeSampler(
        device: any MTLDevice,
        filter: MTLSamplerMinMagFilter,
        addressMode: MTLSamplerAddressMode
    ) throws -> any MTLSamplerState {
        let desc = MTLSamplerDescriptor()
        desc.minFilter = filter
        desc.magFilter = filter
        desc.mipFilter = .notMipmapped
        desc.sAddressMode = addressMode
        desc.tAddressMode = addressMode
        guard let sampler = device.makeSamplerState(descriptor: desc) else {
            throw OpenStarMetalError.pipelineCreationFailed("Sampler creation failed.")
        }
        return sampler
    }
}
