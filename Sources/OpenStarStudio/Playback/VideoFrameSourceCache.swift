@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Metal
import OpenStarCore
import OpenStarMetal

private struct FrameCacheKey: Hashable, Sendable {
    let assetID: AssetID
    let frameIndex: Int64
}

private final class StagingUploadRef: @unchecked Sendable {
    let staging: any MTLTexture
    init(_ staging: any MTLTexture) { self.staging = staging }
}

/// Thread-safe LRU GPU texture decoder & cache for scrubbing/playing `.mov`, `.mp4`, and
/// image (`PNG`/`JPEG`/`HEIC`) project assets into `.private` Metal textures.
public final class VideoFrameSourceCache: @unchecked Sendable {
    public let deviceContext: MetalDeviceContext
    public let maxEntries: Int

    private let lock = NSLock()
    private var textureCache: [FrameCacheKey: any MTLTexture] = [:]
    private var lruOrder: [FrameCacheKey] = []
    private var generators: [URL: AVAssetImageGenerator] = [:]

    public init(deviceContext: MetalDeviceContext, maxEntries: Int = 24) {
        self.deviceContext = deviceContext
        self.maxEntries = Swift.max(2, maxEntries)
    }

    public var cachedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return textureCache.count
    }

    /// Evicts all cached GPU textures and `AVAssetImageGenerator` instances (ideal for iOS memory warnings).
    public func purgeCache() {
        lock.lock()
        textureCache.removeAll()
        lruOrder.removeAll()
        generators.removeAll()
        lock.unlock()
    }

    /// Resolves and caches a GPU `MTLTexture` for a registered project `MediaAsset` at `time`.
    public func texture(
        for assetID: AssetID,
        in project: OpenStarProject,
        projectDirectory: URL,
        at time: MediaTime,
        frameRate: FrameRate = .fps30,
        maxSize: PixelSize? = nil
    ) throws -> (any MTLTexture)? {
        guard let asset = project.assets[assetID] else { return nil }
        let fileURL = projectDirectory.appendingPathComponent(asset.relativePath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }

        let quantizedFrame: Int64 = (asset.kind == .photo) ? 0 : time.frameIndex(at: frameRate)
        let key = FrameCacheKey(assetID: assetID, frameIndex: quantizedFrame)

        lock.lock()
        if let hit = textureCache[key] {
            lruOrder.removeAll { $0 == key }
            lruOrder.append(key)
            lock.unlock()
            return hit
        }
        lock.unlock()

        let decoded: any MTLTexture
        switch asset.kind {
        case .photo:
            decoded = try decodeImageTexture(from: fileURL, maxSize: maxSize)
        case .video, .bakedClip:
            decoded = try decodeVideoFrame(from: fileURL, at: time, maxSize: maxSize)
        case .audio, .font, .lut3D:
            return nil
        }

        store(decoded, for: key)
        return decoded
    }

    /// Decodes a single frame from a video file at `time` into a `.private` `bgra8Unorm` `MTLTexture`.
    public func decodeVideoFrame(
        from url: URL,
        at time: MediaTime,
        maxSize: PixelSize? = nil
    ) throws -> any MTLTexture {
        let generator = imageGenerator(for: url, maxSize: maxSize)
        var actualTime = CMTime.zero
        let cgImage: CGImage
        do {
            cgImage = try generator.copyCGImage(at: time.cmTime, actualTime: &actualTime)
        } catch {
            throw OpenStarStudioError.unsupportedMediaImport(
                "Failed to decode video frame at \(time.seconds)s from \(url.lastPathComponent): \(error.localizedDescription)"
            )
        }
        return try uploadCGImageToPrivateTexture(cgImage)
    }

    /// Decodes a still image (`PNG`/`JPEG`/`HEIC`) into a `.private` `bgra8Unorm` `MTLTexture`.
    public func decodeImageTexture(
        from url: URL,
        maxSize: PixelSize? = nil
    ) throws -> any MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw OpenStarStudioError.unsupportedMediaImport(url.path)
        }
        let cgImage: CGImage?
        if let maxSize {
            let maxEdge = Swift.max(maxSize.width, maxSize.height)
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
        } else {
            cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        guard let resolved = cgImage else {
            throw OpenStarStudioError.unsupportedMediaImport(url.path)
        }
        return try uploadCGImageToPrivateTexture(resolved)
    }

    /// Converts a `CGImage` into a GPU `.private` `bgra8Unorm` texture via a one-shot `.shared` staging blit.
    public func uploadCGImageToPrivateTexture(_ cgImage: CGImage) throws -> any MTLTexture {
        let width = Swift.max(1, cgImage.width)
        let height = Swift.max(1, cgImage.height)
        let bytesPerRow = width * 4

        var pixelData = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        let drew: Bool = pixelData.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }

        let stagingDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        stagingDesc.storageMode = .shared
        stagingDesc.usage = [.shaderRead]

        let privateDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        privateDesc.storageMode = .private
        privateDesc.usage = [.shaderRead, .renderTarget]

        guard let staging = deviceContext.device.makeTexture(descriptor: stagingDesc),
              let privateTex = deviceContext.device.makeTexture(descriptor: privateDesc) else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }

        pixelData.withUnsafeBytes { rawBuf in
            guard let ptr = rawBuf.baseAddress else { return }
            staging.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: bytesPerRow
            )
        }

        guard let cmd = deviceContext.commandQueue.makeCommandBuffer(),
              let blit = cmd.makeBlitCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        blit.copy(
            from: staging,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: privateTex,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
        let keepAlive = StagingUploadRef(staging)
        cmd.addCompletedHandler { _ in _ = keepAlive }
        cmd.commit()
        cmd.waitUntilCompleted()
        return privateTex
    }

    private func imageGenerator(for url: URL, maxSize: PixelSize?) -> AVAssetImageGenerator {
        lock.lock()
        if let existing = generators[url] {
            if let maxSize {
                existing.maximumSize = CGSize(width: maxSize.width, height: maxSize.height)
            }
            lock.unlock()
            return existing
        }
        lock.unlock()

        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        if let maxSize {
            gen.maximumSize = CGSize(width: maxSize.width, height: maxSize.height)
        }

        lock.lock()
        if generators.count >= 16 {
            generators.removeAll()
        }
        generators[url] = gen
        lock.unlock()
        return gen
    }

    private func store(_ texture: any MTLTexture, for key: FrameCacheKey) {
        lock.lock()
        textureCache[key] = texture
        lruOrder.removeAll { $0 == key }
        lruOrder.append(key)
        while lruOrder.count > maxEntries {
            let evicted = lruOrder.removeFirst()
            textureCache.removeValue(forKey: evicted)
        }
        lock.unlock()
    }
}
