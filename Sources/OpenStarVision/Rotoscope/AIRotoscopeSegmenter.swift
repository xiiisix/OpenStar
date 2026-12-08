import Foundation
@preconcurrency import CoreVideo
@preconcurrency import Vision
import Metal
import OpenStarCore
import OpenStarMetal

private struct RotoscopeCacheKey: Hashable, Sendable {
    let layerID: LayerID
    let frameIndex: Int64
    let quality: AIRotoscopeQuality
}

private final class CachedMaskEntry: @unchecked Sendable {
    let maskBuffer: CVPixelBuffer

    init(maskBuffer: CVPixelBuffer) {
        self.maskBuffer = maskBuffer
    }
}

public extension AIRotoscopeQuality {
    var visionQualityLevel: VNGeneratePersonSegmentationRequest.QualityLevel {
        switch self {
        case .fast: return .fast
        case .balanced: return .balanced
        case .accurate: return .accurate
        }
    }
}

/// Executes `VNGeneratePersonSegmentationRequest` with a thread-safe per-frame LRU mask cache
/// and graceful empty-alpha fallback when no person is detected in a frame.
public final class AIRotoscopeSegmenter: @unchecked Sendable {
    public let device: any MTLDevice
    public let textureCache: MetalTextureCache
    public let maxCacheEntries: Int

    private let lock = NSLock()
    private var cache: [RotoscopeCacheKey: CachedMaskEntry] = [:]
    private var lruKeys: [RotoscopeCacheKey] = []

    public init(
        deviceContext: MetalDeviceContext,
        textureCache: MetalTextureCache? = nil,
        maxCacheEntries: Int = 32
    ) throws {
        self.device = deviceContext.device
        self.textureCache = try textureCache ?? MetalTextureCache(device: deviceContext.device)
        self.maxCacheEntries = max(1, maxCacheEntries)
    }

    public var cachedEntryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    public func clearCache() {
        lock.lock()
        cache.removeAll()
        lruKeys.removeAll()
        lock.unlock()
    }

    /// Generates (or retrieves cached) `kCVPixelFormatType_OneComponent8` person matte.
    /// Returns an empty zero-alpha `CVPixelBuffer` cleanly if no person appears in the frame.
    public func segmentPixelBuffer(
        layerID: LayerID,
        frameIndex: Int64,
        pixelBuffer: CVPixelBuffer,
        quality: AIRotoscopeQuality = .accurate
    ) throws -> CVPixelBuffer {
        let key = RotoscopeCacheKey(layerID: layerID, frameIndex: frameIndex, quality: quality)
        lock.lock()
        if let hit = cache[key] {
            lruKeys.removeAll { $0 == key }
            lruKeys.append(key)
            lock.unlock()
            return hit.maskBuffer
        }
        lock.unlock()

        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = quality.visionQualityLevel
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        let maskBuffer: CVPixelBuffer
        do {
            try handler.perform([request])
            if let observation = request.results?.first {
                maskBuffer = observation.pixelBuffer
            } else {
                maskBuffer = try Self.makeBlankOneComponent8Buffer(
                    width: max(1, CVPixelBufferGetWidth(pixelBuffer)),
                    height: max(1, CVPixelBufferGetHeight(pixelBuffer))
                )
            }
        } catch {
            // Gracefully return empty alpha mask rather than crashing UI playback if detector fails
            maskBuffer = try Self.makeBlankOneComponent8Buffer(
                width: max(1, CVPixelBufferGetWidth(pixelBuffer)),
                height: max(1, CVPixelBufferGetHeight(pixelBuffer))
            )
        }

        let entry = CachedMaskEntry(maskBuffer: maskBuffer)
        lock.lock()
        cache[key] = entry
        lruKeys.removeAll { $0 == key }
        lruKeys.append(key)
        while lruKeys.count > maxCacheEntries {
            let evicted = lruKeys.removeFirst()
            cache.removeValue(forKey: evicted)
        }
        lock.unlock()

        return maskBuffer
    }

    /// Zero-copy bridges the segmented matte `CVPixelBuffer` to an `.r8Unorm` `MTLTexture`.
    public func segmentToTexture(
        layerID: LayerID,
        frameIndex: Int64,
        pixelBuffer: CVPixelBuffer,
        quality: AIRotoscopeQuality = .accurate
    ) throws -> ZeroCopyTextureRef {
        let maskBuffer = try segmentPixelBuffer(
            layerID: layerID,
            frameIndex: frameIndex,
            pixelBuffer: pixelBuffer,
            quality: quality
        )
        return try textureCache.makeTexture(from: maskBuffer, pixelFormat: .r8Unorm, planeIndex: 0)
    }

    /// Creates a shared empty zero-alpha `.r8Unorm` texture for blank-person fallback rendering.
    public func makeEmptyMaskTexture(width: Int, height: Int) throws -> any MTLTexture {
        let w = max(1, width)
        let h = max(1, height)
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw OpenStarVisionError.segmentationFailed("Failed to allocate empty \(w)x\(h) mask texture.")
        }
        let zeros = [UInt8](repeating: 0, count: w * h)
        tex.replace(
            region: MTLRegionMake2D(0, 0, w, h),
            mipmapLevel: 0,
            withBytes: zeros,
            bytesPerRow: w
        )
        return tex
    }

    private static func makeBlankOneComponent8Buffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var bufferOut: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_OneComponent8,
            attrs as CFDictionary,
            &bufferOut
        )
        guard status == kCVReturnSuccess, let buffer = bufferOut else {
            throw OpenStarVisionError.segmentationFailed("CVPixelBufferCreate failed with status \(status).")
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
            memset(base, 0, bytesPerRow * height)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }
}
