import Foundation
import Metal
import simd
import OpenStarCore
import OpenStarMetal

public enum CubeLUTError: Error, Sendable, Equatable, LocalizedError {
    case invalidFormat(String)
    case unsupportedDimension(Int)
    case dataCountMismatch(expected: Int, actual: Int)
    case invalidNumericValue(line: Int, text: String)

    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let reason):
            return "Invalid .cube 3D LUT format: \(reason)"
        case .unsupportedDimension(let size):
            return "Unsupported 3D LUT dimension \(size); expected 2...65."
        case .dataCountMismatch(let expected, let actual):
            return "3D LUT expected \(expected) RGB triplets, found \(actual)."
        case .invalidNumericValue(let line, let text):
            return "Invalid float triplet at .cube line \(line): '\(text)'."
        }
    }
}

/// Parsed `.cube` 3D Lookup Table ready for upload to `MTLTextureType.type3D`.
public struct LUT3DData: Sendable, Equatable {
    public var title: String
    public var dimension: Int
    public var domainMin: SIMD3<Float>
    public var domainMax: SIMD3<Float>
    /// Flat R-fastest, G-middle, B-outermost RGB floats (`dimension^3 * 3` elements).
    public var rgbValues: [Float]

    public init(
        title: String,
        dimension: Int,
        domainMin: SIMD3<Float> = SIMD3<Float>(0, 0, 0),
        domainMax: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        rgbValues: [Float]
    ) {
        self.title = title
        self.dimension = dimension
        self.domainMin = domainMin
        self.domainMax = domainMax
        self.rgbValues = rgbValues
    }
}

/// Standards-compliant Adobe/DaVinci `.cube` 3D LUT parser and Metal `type3D` uploader.
public enum CubeLUTParser {
    public static func parse(fileURL: URL) throws -> LUT3DData {
        let text = try String(contentsOf: fileURL, encoding: .utf8)
        return try parse(text)
    }

    public static func parse(_ text: String) throws -> LUT3DData {
        var title = "Untitled LUT"
        var dimension: Int?
        var domainMin = SIMD3<Float>(0, 0, 0)
        var domainMax = SIMD3<Float>(1, 1, 1)
        var rgbValues: [Float] = []

        let lines = text.components(separatedBy: .newlines)
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let noComment: String
            if let hashIdx = rawLine.firstIndex(of: "#") {
                noComment = String(rawLine[..<hashIdx])
            } else {
                noComment = rawLine
            }

            let trimmed = noComment.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let keyword = parts.first else { continue }

            switch keyword.uppercased() {
            case "TITLE":
                let rawTitle = trimmed.dropFirst(keyword.count)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !rawTitle.isEmpty {
                    title = rawTitle
                }

            case "LUT_1D_SIZE":
                throw CubeLUTError.invalidFormat("1D LUTs are not supported; expected LUT_3D_SIZE.")

            case "LUT_3D_SIZE":
                guard parts.count == 2, let size = Int(parts[1]) else {
                    throw CubeLUTError.invalidFormat("Malformed LUT_3D_SIZE at line \(lineNumber).")
                }
                guard (2...65).contains(size) else {
                    throw CubeLUTError.unsupportedDimension(size)
                }
                dimension = size
                rgbValues.reserveCapacity(size * size * size * 3)

            case "DOMAIN_MIN":
                guard parts.count == 4,
                      let r = Float(parts[1]),
                      let g = Float(parts[2]),
                      let b = Float(parts[3]) else {
                    throw CubeLUTError.invalidNumericValue(line: lineNumber, text: trimmed)
                }
                domainMin = SIMD3<Float>(r, g, b)

            case "DOMAIN_MAX":
                guard parts.count == 4,
                      let r = Float(parts[1]),
                      let g = Float(parts[2]),
                      let b = Float(parts[3]) else {
                    throw CubeLUTError.invalidNumericValue(line: lineNumber, text: trimmed)
                }
                domainMax = SIMD3<Float>(r, g, b)

            default:
                guard parts.count == 3,
                      let r = Float(parts[0]),
                      let g = Float(parts[1]),
                      let b = Float(parts[2]),
                      r.isFinite, g.isFinite, b.isFinite else {
                    throw CubeLUTError.invalidNumericValue(line: lineNumber, text: trimmed)
                }
                rgbValues.append(r)
                rgbValues.append(g)
                rgbValues.append(b)
            }
        }

        guard let dim = dimension else {
            throw CubeLUTError.invalidFormat("Missing LUT_3D_SIZE directive.")
        }
        let expectedEntries = dim * dim * dim
        let actualEntries = rgbValues.count / 3
        guard rgbValues.count == expectedEntries * 3 else {
            throw CubeLUTError.dataCountMismatch(expected: expectedEntries, actual: actualEntries)
        }

        return LUT3DData(
            title: title,
            dimension: dim,
            domainMin: domainMin,
            domainMax: domainMax,
            rgbValues: rgbValues
        )
    }

    public static func makeIdentityLUT(dimension: Int = 17) -> LUT3DData {
        let dim = min(max(dimension, 2), 65)
        var values: [Float] = []
        values.reserveCapacity(dim * dim * dim * 3)
        let denom = Float(dim - 1)
        for b in 0..<dim {
            for g in 0..<dim {
                for r in 0..<dim {
                    values.append(Float(r) / denom)
                    values.append(Float(g) / denom)
                    values.append(Float(b) / denom)
                }
            }
        }
        return LUT3DData(title: "Identity", dimension: dim, rgbValues: values)
    }

    public static func makeMetalTexture(
        from lut: LUT3DData,
        device: any MTLDevice
    ) throws -> any MTLTexture {
        let dim = lut.dimension
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba16Unorm
        desc.width = dim
        desc.height = dim
        desc.depth = dim
        desc.mipmapLevelCount = 1
        desc.usage = [.shaderRead]
        desc.storageMode = .shared

        guard let texture = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: dim, height: dim)
        }

        let texelCount = dim * dim * dim
        var rgba16 = [UInt16](repeating: 65535, count: texelCount * 4)
        for idx in 0..<texelCount {
            let base3 = idx * 3
            let base4 = idx * 4
            let r = min(max(lut.rgbValues[base3], 0.0), 1.0)
            let g = min(max(lut.rgbValues[base3 + 1], 0.0), 1.0)
            let b = min(max(lut.rgbValues[base3 + 2], 0.0), 1.0)
            rgba16[base4] = UInt16((r * 65535.0).rounded())
            rgba16[base4 + 1] = UInt16((g * 65535.0).rounded())
            rgba16[base4 + 2] = UInt16((b * 65535.0).rounded())
            rgba16[base4 + 3] = 65535
        }

        let bytesPerRow = dim * MemoryLayout<UInt16>.stride * 4
        let bytesPerImage = dim * bytesPerRow
        rgba16.withUnsafeBytes { rawBytes in
            guard let ptr = rawBytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake3D(0, 0, 0, dim, dim, dim),
                mipmapLevel: 0,
                slice: 0,
                withBytes: ptr,
                bytesPerRow: bytesPerRow,
                bytesPerImage: bytesPerImage
            )
        }
        return texture
    }
}

/// Thread-safe cache of GPU `MTLTexture` 3D LUTs keyed by project `AssetID`.
public final class CubeLUTCache: @unchecked Sendable {
    public struct Entry: @unchecked Sendable {
        public let lut: LUT3DData
        public let texture: any MTLTexture
    }

    private let device: any MTLDevice
    private let lock = NSLock()
    private var entries: [AssetID: Entry] = [:]
    private var cachedIdentity: Entry?

    public init(device: any MTLDevice) {
        self.device = device
    }

    @discardableResult
    public func register(assetID: AssetID, lut: LUT3DData) throws -> Entry {
        let texture = try CubeLUTParser.makeMetalTexture(from: lut, device: device)
        let entry = Entry(lut: lut, texture: texture)
        lock.lock()
        entries[assetID] = entry
        lock.unlock()
        return entry
    }

    @discardableResult
    public func register(assetID: AssetID, cubeFileURL: URL) throws -> Entry {
        let lut = try CubeLUTParser.parse(fileURL: cubeFileURL)
        return try register(assetID: assetID, lut: lut)
    }

    public func entry(for assetID: AssetID?) throws -> Entry {
        if let id = assetID {
            lock.lock()
            let hit = entries[id]
            lock.unlock()
            if let hit { return hit }
        }

        lock.lock()
        if let existing = cachedIdentity {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let identityData = CubeLUTParser.makeIdentityLUT(dimension: 17)
        let identityTex = try CubeLUTParser.makeMetalTexture(from: identityData, device: device)
        let created = Entry(lut: identityData, texture: identityTex)
        lock.lock()
        cachedIdentity = created
        lock.unlock()
        return created
    }

    public func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }
}
