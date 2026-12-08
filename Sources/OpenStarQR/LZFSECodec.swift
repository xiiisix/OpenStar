import Foundation
import Compression

/// Pure Swift IEEE 802.3 CRC-32 checksum used to guarantee integrity of compressed QR presets.
public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var crc = UInt32(index)
        for _ in 0..<8 {
            if (crc & 1) != 0 {
                crc = 0xEDB88320 ^ (crc >> 1)
            } else {
                crc >>= 1
            }
        }
        return crc
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let tableIndex = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[tableIndex] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

/// Framed LZFSE compressor & decompressor using Apple's native `Compression` framework.
///
/// Binary layout (14-byte header + payload):
/// - `[0..3]`   Magic: `"OSQR"` (`0x4F 0x53 0x51 0x52`)
/// - `[4]`      Version: `0x01`
/// - `[5]`      Flags: bit `0` (`1` = LZFSE compressed, `0` = raw uncompressed)
/// - `[6..9]`   Uncompressed byte count (big-endian `UInt32`)
/// - `[10..13]` IEEE 802.3 CRC-32 of uncompressed bytes (big-endian `UInt32`)
/// - `[14..]`   Payload bytes
public enum LZFSECodec {
    private static let flagCompressed: UInt8 = 0x01

    public static func compressFramed(_ raw: Data) throws -> Data {
        guard raw.count <= Int(UInt32.max) else {
            throw OpenStarQRError.compressionFailed
        }

        let crc = CRC32.checksum(raw)
        var payload = raw
        var isCompressed = false

        if !raw.isEmpty {
            let dstCapacity = max(raw.count + 64, 128)
            var compressedBuffer = Data(count: dstCapacity)
            let compressedSize = compressedBuffer.withUnsafeMutableBytes { dstBytes in
                raw.withUnsafeBytes { srcBytes in
                    guard let dstPtr = dstBytes.bindMemory(to: UInt8.self).baseAddress,
                          let srcPtr = srcBytes.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_encode_buffer(
                        dstPtr,
                        dstCapacity,
                        srcPtr,
                        raw.count,
                        nil,
                        COMPRESSION_LZFSE
                    )
                }
            }
            if compressedSize > 0 && compressedSize < raw.count {
                compressedBuffer.removeSubrange(compressedSize..<compressedBuffer.count)
                payload = compressedBuffer
                isCompressed = true
            }
        }

        var framed = Data()
        framed.reserveCapacity(OpenStarQRConstants.headerByteCount + payload.count)
        framed.append(contentsOf: OpenStarQRConstants.magicBytes)
        framed.append(OpenStarQRConstants.formatVersion)
        framed.append(isCompressed ? flagCompressed : 0x00)
        appendBigEndianUInt32(UInt32(raw.count), to: &framed)
        appendBigEndianUInt32(crc, to: &framed)
        framed.append(payload)
        return framed
    }

    public static func decompressFramed(
        _ framed: Data,
        maxOutputBytes: Int = OpenStarQRConstants.maxDecompressedBytes
    ) throws -> Data {
        guard framed.count >= OpenStarQRConstants.headerByteCount else {
            throw OpenStarQRError.invalidMagicHeader
        }

        let header = Array(framed.prefix(OpenStarQRConstants.headerByteCount))
        guard Array(header[0..<4]) == OpenStarQRConstants.magicBytes else {
            throw OpenStarQRError.invalidMagicHeader
        }

        let version = header[4]
        guard version == OpenStarQRConstants.formatVersion else {
            throw OpenStarQRError.unsupportedVersion(version)
        }

        let flags = header[5]
        let isCompressed = (flags & flagCompressed) != 0
        let uncompressedCount = Int(readBigEndianUInt32(from: header, offset: 6))
        let expectedCRC = readBigEndianUInt32(from: header, offset: 10)

        guard uncompressedCount <= maxOutputBytes else {
            throw OpenStarQRError.payloadExceedsDecompressionLimit(
                declaredBytes: uncompressedCount,
                limit: maxOutputBytes
            )
        }

        let payload = Data(framed.dropFirst(OpenStarQRConstants.headerByteCount))
        let output: Data

        if !isCompressed {
            guard payload.count == uncompressedCount else {
                throw OpenStarQRError.decompressionFailed
            }
            output = payload
        } else if uncompressedCount == 0 {
            output = Data()
        } else {
            // Allocate +1 byte so compression_decode_buffer cannot hit a false truncation
            // boundary and we can verify exact uncompressed length.
            let dstCapacity = uncompressedCount + 1
            var decodedBuffer = Data(count: dstCapacity)
            let decodedCount = decodedBuffer.withUnsafeMutableBytes { dstBytes in
                payload.withUnsafeBytes { srcBytes in
                    guard let dstPtr = dstBytes.bindMemory(to: UInt8.self).baseAddress,
                          let srcPtr = srcBytes.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstPtr,
                        dstCapacity,
                        srcPtr,
                        payload.count,
                        nil,
                        COMPRESSION_LZFSE
                    )
                }
            }
            guard decodedCount == uncompressedCount else {
                throw OpenStarQRError.decompressionFailed
            }
            decodedBuffer.removeSubrange(decodedCount..<decodedBuffer.count)
            output = decodedBuffer
        }

        let actualCRC = CRC32.checksum(output)
        guard actualCRC == expectedCRC else {
            throw OpenStarQRError.checksumMismatch(expected: expectedCRC, actual: actualCRC)
        }
        return output
    }

    private static func appendBigEndianUInt32(_ value: UInt32, to data: inout Data) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { bytes in
            data.append(contentsOf: bytes)
        }
    }

    private static func readBigEndianUInt32(from bytes: [UInt8], offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}
