import Foundation
import OpenStarCore

public enum QRErrorCorrectionLevel: String, Sendable, Codable, Hashable, CaseIterable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"
}

public struct QREncodeResult: Sendable, Hashable {
    public var qrString: String
    public var rawJSONByteCount: Int
    public var framedByteCount: Int
    public var compressionRatio: Double
    public var recommendedECC: QRErrorCorrectionLevel
    public var exceedsRecommendedDensity: Bool

    public init(
        qrString: String,
        rawJSONByteCount: Int,
        framedByteCount: Int,
        compressionRatio: Double,
        recommendedECC: QRErrorCorrectionLevel,
        exceedsRecommendedDensity: Bool
    ) {
        self.qrString = qrString
        self.rawJSONByteCount = rawJSONByteCount
        self.framedByteCount = framedByteCount
        self.compressionRatio = compressionRatio
        self.recommendedECC = recommendedECC
        self.exceedsRecommendedDensity = exceedsRecommendedDensity
    }
}

/// Encodes and decodes `OpenStarQRPreset` values using the pipeline:
/// `Compact JSON` <-> `LZFSE + CRC32 Frame` <-> `Base64` <-> `"OSQR1:" QR String`.
public enum QRCodeCodec {
    public static func encode(_ preset: OpenStarQRPreset) throws -> QREncodeResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let rawJSON = try encoder.encode(preset)
        let framed = try LZFSECodec.compressFramed(rawJSON)
        let base64 = framed.base64EncodedString()
        let qrString = OpenStarQRConstants.prefix + base64

        let charCount = qrString.utf8.count
        guard charCount <= OpenStarQRConstants.hardSingleQRMaxChars else {
            throw OpenStarQRError.payloadExceedsQRCapacity(
                charCount: charCount,
                maxChars: OpenStarQRConstants.hardSingleQRMaxChars
            )
        }

        let ecc: QRErrorCorrectionLevel
        if charCount <= 700 {
            ecc = .quartile
        } else if charCount <= 1_500 {
            ecc = .medium
        } else {
            ecc = .low
        }

        let ratio = rawJSON.isEmpty ? 1.0 : Double(framed.count) / Double(rawJSON.count)
        return QREncodeResult(
            qrString: qrString,
            rawJSONByteCount: rawJSON.count,
            framedByteCount: framed.count,
            compressionRatio: ratio,
            recommendedECC: ecc,
            exceedsRecommendedDensity: charCount > OpenStarQRConstants.recommendedSingleQRMaxChars
        )
    }

    public static func decode(_ qrString: String) throws -> OpenStarQRPreset {
        let trimmed = qrString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(OpenStarQRConstants.prefix) else {
            throw OpenStarQRError.invalidPrefix
        }

        let base64Part = String(trimmed.dropFirst(OpenStarQRConstants.prefix.count))
        guard let framed = Data(base64Encoded: base64Part, options: .ignoreUnknownCharacters) else {
            throw OpenStarQRError.invalidBase64
        }

        let rawJSON = try LZFSECodec.decompressFramed(framed)
        let decoder = JSONDecoder()
        let preset: OpenStarQRPreset
        do {
            preset = try decoder.decode(OpenStarQRPreset.self, from: rawJSON)
        } catch {
            throw OpenStarQRError.corruptPresetPayload(error.localizedDescription)
        }

        guard preset.schemaVersion.isCompatible(with: .current) else {
            throw OpenStarQRError.corruptPresetPayload(
                "Incompatible schema version \(preset.schemaVersion.semanticString)."
            )
        }
        return preset
    }
}
