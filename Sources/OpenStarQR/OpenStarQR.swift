import Foundation

/// Protocol constants and capacity thresholds for the `OSQR1` QR preset format.
public enum OpenStarQRConstants {
    public static let prefix = "OSQR1:"
    public static let magicBytes: [UInt8] = [0x4F, 0x53, 0x51, 0x52] // "OSQR"
    public static let formatVersion: UInt8 = 1
    public static let headerByteCount = 14
    /// Safety cap (1 MiB) preventing malformed compressed streams from exhausting memory.
    public static let maxDecompressedBytes = 1_048_576
    /// Recommended QR payload size for reliable handheld camera scanning.
    public static let recommendedSingleQRMaxChars = 2_200
    /// Hard UTF-8 / binary capacity ceiling for QR Version 40-L.
    public static let hardSingleQRMaxChars = 2_950
}

public enum OpenStarQRError: Error, Sendable, Equatable, LocalizedError {
    case compressionFailed
    case decompressionFailed
    case invalidPrefix
    case invalidBase64
    case invalidMagicHeader
    case unsupportedVersion(UInt8)
    case checksumMismatch(expected: UInt32, actual: UInt32)
    case payloadExceedsDecompressionLimit(declaredBytes: Int, limit: Int)
    case payloadExceedsQRCapacity(charCount: Int, maxChars: Int)
    case corruptPresetPayload(String)
    case qrGenerationFailed
    case qrDecodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .compressionFailed:
            return "LZFSE compression failed."
        case .decompressionFailed:
            return "LZFSE decompression failed or produced unexpected byte count."
        case .invalidPrefix:
            return "QR payload does not begin with '\(OpenStarQRConstants.prefix)'."
        case .invalidBase64:
            return "QR payload body is not valid Base64."
        case .invalidMagicHeader:
            return "QR binary frame missing 'OSQR' magic header."
        case .unsupportedVersion(let version):
            return "Unsupported OSQR binary format version \(version)."
        case .checksumMismatch(let expected, let actual):
            return String(format: "CRC-32 mismatch (expected 0x%08X, got 0x%08X).", expected, actual)
        case .payloadExceedsDecompressionLimit(let declared, let limit):
            return "Declared payload size \(declared) bytes exceeds safety limit of \(limit) bytes."
        case .payloadExceedsQRCapacity(let count, let maxChars):
            return "Encoded QR string (\(count) chars) exceeds single QR maximum (\(maxChars) chars)."
        case .corruptPresetPayload(let reason):
            return "Could not decode OpenStar QR preset JSON: \(reason)"
        case .qrGenerationFailed:
            return "CoreImage CIQRCodeGenerator or card rendering failed."
        case .qrDecodingFailed(let reason):
            return "Could not extract an OpenStar QR preset from image: \(reason)"
        }
    }
}
