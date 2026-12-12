@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UIKit
import OpenStarCore
import OpenStarMetal

/// A single decoded timeline filmstrip frame thumbnail.
public struct FilmstripThumbnail: Sendable, Equatable {
    public var time: MediaTime
    public var jpegData: Data
    public var width: Int
    public var height: Int

    public init(time: MediaTime, jpegData: Data, width: Int, height: Int) {
        self.time = time
        self.jpegData = jpegData
        self.width = width
        self.height = height
    }
}

/// Generates timeline clip filmstrip thumbnails (with thread-safe LRU cache) and renders
/// live Metal GPU project cover posters (`poster.jpg`) for the Projects Hub gallery.
public final class ThumbnailStripGenerator: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack
    private let lock = NSLock()
    private var stripCache: [String: [FilmstripThumbnail]] = [:]

    public init(renderStack: OpenStarRenderStack) {
        self.renderStack = renderStack
    }

    public func purgeCache() {
        lock.lock()
        stripCache.removeAll()
        lock.unlock()
    }

    /// Extracts `count` evenly spaced JPEG thumbnails across `range` from a video file,
    /// caching results in memory for silky 120fps timeline scrolling.
    public func generateFilmstrip(
        for videoURL: URL,
        range: MediaTimeRange,
        count: Int = 6,
        maxSize: PixelSize = PixelSize(width: 120, height: 160),
        jpegQuality: Double = 0.72
    ) throws -> [FilmstripThumbnail] {
        let clampedCount = Swift.max(1, Swift.min(count, 24))
        let cacheKey = "\(videoURL.path)|\(range.start.value):\(range.duration.value)|\(clampedCount)|\(maxSize.width)x\(maxSize.height)"

        lock.lock()
        if let hit = stripCache[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSize.width, height: maxSize.height)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)

        let startSec = Swift.max(0.0, range.start.seconds)
        let durSec = Swift.max(0.0, range.duration.seconds)

        var thumbnails: [FilmstripThumbnail] = []
        thumbnails.reserveCapacity(clampedCount)

        for i in 0..<clampedCount {
            let fraction = clampedCount == 1 ? 0.5 : Double(i) / Double(clampedCount - 1)
            let sampleTime = MediaTime(seconds: startSec + durSec * fraction)
            var actual = CMTime.zero
            guard let cgImage = try? generator.copyCGImage(at: sampleTime.cmTime, actualTime: &actual) else {
                continue
            }
            let uiImage = UIImage(cgImage: cgImage)
            if let jpeg = uiImage.jpegData(compressionQuality: CGFloat(min(max(jpegQuality, 0.2), 1.0))) {
                thumbnails.append(FilmstripThumbnail(
                    time: sampleTime,
                    jpegData: jpeg,
                    width: cgImage.width,
                    height: cgImage.height
                ))
            }
        }

        lock.lock()
        if stripCache.count > 48 {
            stripCache.removeAll()
        }
        stripCache[cacheKey] = thumbnails
        lock.unlock()
        return thumbnails
    }

    /// Renders a live Metal GPU frame of `composition` at `time` and returns a `CGImage` poster
    /// (including all active shaders, 3D Text, Neon Paint, and masks).
    public func renderCompositionPoster(
        composition: MultiLayerComposition,
        canvas: CanvasSettings,
        at time: MediaTime = .zero,
        sources: LayerTextureSource = LayerTextureSource(),
        maxEdge: Int = 512
    ) throws -> CGImage {
        let ratio = canvas.aspectRatio.ratio
        let targetWidth: Int
        let targetHeight: Int
        if ratio >= 1.0 {
            targetWidth = Swift.max(32, maxEdge - maxEdge % 2)
            let h = Int((Double(targetWidth) / ratio).rounded())
            targetHeight = Swift.max(32, h - h % 2)
        } else {
            targetHeight = Swift.max(32, maxEdge - maxEdge % 2)
            let w = Int((Double(targetHeight) * ratio).rounded())
            targetWidth = Swift.max(32, w - w % 2)
        }

        var posterCanvas = canvas
        posterCanvas.resolution = PixelSize(width: targetWidth, height: targetHeight)

        let renderTarget = try renderStack.textureCache.makeRenderTarget(
            width: targetWidth,
            height: targetHeight,
            pixelFormat: .bgra8Unorm
        )

        let readDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: targetWidth,
            height: targetHeight,
            mipmapped: false
        )
        readDesc.storageMode = .shared
        readDesc.usage = [.shaderRead]
        guard let staging = renderStack.deviceContext.device.makeTexture(descriptor: readDesc),
              let cmd = renderStack.deviceContext.commandQueue.makeCommandBuffer() else {
            throw OpenStarMetalError.textureCreationFailed(width: targetWidth, height: targetHeight)
        }

        try renderStack.renderCompositionFrame(
            composition: composition,
            canvas: posterCanvas,
            at: time,
            sources: sources,
            into: renderTarget,
            commandBuffer: cmd
        )

        guard let blit = cmd.makeBlitCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        blit.copy(
            from: renderTarget,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: targetWidth, height: targetHeight, depth: 1),
            to: staging,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        let bytesPerRow = targetWidth * 4
        var bgraBytes = [UInt8](repeating: 0, count: bytesPerRow * targetHeight)
        staging.getBytes(
            &bgraBytes,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, targetWidth, targetHeight),
            mipmapLevel: 0
        )

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let data = Data(bgraBytes)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(
                width: targetWidth,
                height: targetHeight,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            throw OpenStarMetalError.textureCreationFailed(width: targetWidth, height: targetHeight)
        }
        return cgImage
    }

    /// Renders and saves `poster.jpg` atomically inside `projectDirectory` for the Projects Hub.
    @discardableResult
    public func saveProjectPoster(
        composition: MultiLayerComposition,
        canvas: CanvasSettings,
        to projectDirectory: URL,
        at time: MediaTime = .zero,
        maxEdge: Int = 512,
        jpegQuality: Double = 0.82
    ) throws -> URL {
        let cgImage = try renderCompositionPoster(
            composition: composition,
            canvas: canvas,
            at: time,
            maxEdge: maxEdge
        )
        let uiImage = UIImage(cgImage: cgImage)
        guard let jpeg = uiImage.jpegData(compressionQuality: CGFloat(min(max(jpegQuality, 0.2), 1.0))) else {
            throw OpenStarStudioError.exportFinishFailed("Failed to encode poster JPEG.")
        }
        try FileManager.default.createDirectory(at: projectDirectory, withIntermediateDirectories: true)
        let posterURL = projectDirectory.appendingPathComponent("poster.jpg")
        try jpeg.write(to: posterURL, options: .atomic)
        return posterURL
    }
}
