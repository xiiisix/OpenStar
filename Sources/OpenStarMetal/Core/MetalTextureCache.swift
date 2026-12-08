import Foundation
import Metal
@preconcurrency import CoreVideo

/// Pins the underlying `CVMetalTexture` / `IOSurface` alive alongside its `MTLTexture`
/// until GPU command execution completes.
public final class ZeroCopyTextureRef: @unchecked Sendable {
    public let texture: any MTLTexture
    private let cvTexture: CVMetalTexture?

    public init(texture: any MTLTexture, cvTexture: CVMetalTexture? = nil) {
        self.texture = texture
        self.cvTexture = cvTexture
    }
}

/// Thread-safe `CVMetalTextureCache` bridge converting `CVPixelBuffer` (BGRA and bi-planar NV12)
/// to zero-copy `MTLTexture`s and allocating render-target textures.
public final class MetalTextureCache: @unchecked Sendable {
    private let device: any MTLDevice
    private let cache: CVMetalTextureCache
    private let lock = NSLock()

    public init(device: any MTLDevice) throws {
        var createdCache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &createdCache)
        guard status == kCVReturnSuccess, let cache = createdCache else {
            throw OpenStarMetalError.textureCacheCreationFailed(status)
        }
        self.device = device
        self.cache = cache
    }

    public func makeTexture(
        from pixelBuffer: CVPixelBuffer,
        pixelFormat: MTLPixelFormat = .bgra8Unorm,
        planeIndex: Int = 0
    ) throws -> ZeroCopyTextureRef {
        let width: Int
        let height: Int
        if CVPixelBufferIsPlanar(pixelBuffer) {
            width = CVPixelBufferGetWidthOfPlane(pixelBuffer, planeIndex)
            height = CVPixelBufferGetHeightOfPlane(pixelBuffer, planeIndex)
        } else {
            width = CVPixelBufferGetWidth(pixelBuffer)
            height = CVPixelBufferGetHeight(pixelBuffer)
        }

        lock.lock()
        defer { lock.unlock() }

        var cvTextureOut: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            cache,
            pixelBuffer,
            nil,
            pixelFormat,
            width,
            height,
            planeIndex,
            &cvTextureOut
        )
        guard status == kCVReturnSuccess,
              let cvTexture = cvTextureOut,
              let mtlTexture = CVMetalTextureGetTexture(cvTexture) else {
            throw OpenStarMetalError.textureCacheBindingFailed(status)
        }
        return ZeroCopyTextureRef(texture: mtlTexture, cvTexture: cvTexture)
    }

    public func makeNV12Textures(
        from pixelBuffer: CVPixelBuffer
    ) throws -> (y: ZeroCopyTextureRef, cbCr: ZeroCopyTextureRef) {
        let yRef = try makeTexture(from: pixelBuffer, pixelFormat: .r8Unorm, planeIndex: 0)
        let cbCrRef = try makeTexture(from: pixelBuffer, pixelFormat: .rg8Unorm, planeIndex: 1)
        return (yRef, cbCrRef)
    }

    public func makeRenderTarget(
        width: Int,
        height: Int,
        pixelFormat: MTLPixelFormat = .bgra8Unorm,
        usage: MTLTextureUsage = [.renderTarget, .shaderRead, .shaderWrite]
    ) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: max(1, width),
            height: max(1, height),
            mipmapped: false
        )
        desc.usage = usage
        desc.storageMode = .private
        guard let texture = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }
        return texture
    }

    public func flush() {
        lock.lock()
        CVMetalTextureCacheFlush(cache, 0)
        lock.unlock()
    }
}
