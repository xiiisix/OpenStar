import Foundation
import Metal
import OpenStarCore
import OpenStarMetal

public struct TemporalRingState: @unchecked Sendable {
    public let arrayTexture: any MTLTexture
    public let currentSlice: UInt32
    public let historyCount: UInt32
    public let ringCapacity: UInt32

    public init(
        arrayTexture: any MTLTexture,
        currentSlice: UInt32,
        historyCount: UInt32,
        ringCapacity: UInt32
    ) {
        self.arrayTexture = arrayTexture
        self.currentSlice = currentSlice
        self.historyCount = historyCount
        self.ringCapacity = ringCapacity
    }
}

/// Thread-safe `MTLTexture` `.type2DArray` ring buffer storing up to `32` recent frames
/// per temporal effect (`#8 Split Screen Delay`, `#9 Echo`, `#10 Slit-Scan`).
public final class TemporalFrameHistoryRing: @unchecked Sendable {
    public static let defaultCapacity: Int = 32

    private struct Entry {
        var arrayTexture: any MTLTexture
        var nextWriteSlice: Int
        var count: Int
        var capacity: Int
        var width: Int
        var height: Int
        var pixelFormat: MTLPixelFormat
    }

    private let device: any MTLDevice
    private let capacity: Int
    private let lock = NSLock()
    private var entries: [EffectInstanceID: Entry] = [:]

    public init(device: any MTLDevice, capacity: Int = TemporalFrameHistoryRing.defaultCapacity) {
        self.device = device
        self.capacity = min(max(capacity, 2), 64)
    }

    public func pushFrame(
        _ texture: any MTLTexture,
        for effectID: EffectInstanceID,
        commandBuffer: any MTLCommandBuffer
    ) throws -> TemporalRingState {
        let width = max(1, texture.width)
        let height = max(1, texture.height)
        let format = texture.pixelFormat

        lock.lock()
        var entry: Entry
        if let existing = entries[effectID],
           existing.width == width,
           existing.height == height,
           existing.pixelFormat == format {
            entry = existing
        } else {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.textureType = .type2DArray
            desc.arrayLength = capacity
            desc.usage = [.shaderRead]
            desc.storageMode = .private
            guard let arrayTex = device.makeTexture(descriptor: desc) else {
                lock.unlock()
                throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
            }
            entry = Entry(
                arrayTexture: arrayTex,
                nextWriteSlice: 0,
                count: 0,
                capacity: capacity,
                width: width,
                height: height,
                pixelFormat: format
            )
        }

        let targetSlice = entry.nextWriteSlice
        entry.nextWriteSlice = (entry.nextWriteSlice + 1) % entry.capacity
        entry.count = min(entry.count + 1, entry.capacity)
        entries[effectID] = entry
        lock.unlock()

        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        blit.copy(
            from: texture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: entry.arrayTexture,
            destinationSlice: targetSlice,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()

        return TemporalRingState(
            arrayTexture: entry.arrayTexture,
            currentSlice: UInt32(targetSlice),
            historyCount: UInt32(entry.count),
            ringCapacity: UInt32(entry.capacity)
        )
    }

    public func reset(for effectID: EffectInstanceID) {
        lock.lock()
        entries.removeValue(forKey: effectID)
        lock.unlock()
    }

    public func resetAll() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }
}
