import XCTest
@testable import OpenStarQR

final class LZFSECodecTests: XCTestCase {
    func testCRC32StandardVector() {
        let data = Data("123456789".utf8)
        XCTAssertEqual(CRC32.checksum(data), 0xCBF4_3926)
    }

    func testEmptyAndTinyRoundTrip() throws {
        let empty = Data()
        let emptyFramed = try LZFSECodec.compressFramed(empty)
        XCTAssertEqual(try LZFSECodec.decompressFramed(emptyFramed), empty)

        let tiny = Data("Hi".utf8)
        let tinyFramed = try LZFSECodec.compressFramed(tiny)
        XCTAssertEqual(try LZFSECodec.decompressFramed(tinyFramed), tiny)
    }

    func testLZFSECompressesRepetitiveJSONAndVerifiesIntegrity() throws {
        let repeatedJSON = Data(
            String(repeating: #"{"baseValue":1.0,"keyframes":[],"mix":1.0},"#, count: 60).utf8
        )
        let framed = try LZFSECodec.compressFramed(repeatedJSON)
        XCTAssertLessThan(framed.count, repeatedJSON.count)

        let restored = try LZFSECodec.decompressFramed(framed)
        XCTAssertEqual(restored, repeatedJSON)

        // Flip a bit in the payload and verify CRC-32 or decompression failure catches it
        var corrupted = framed
        corrupted[corrupted.count - 1] ^= 0xFF
        XCTAssertThrowsError(try LZFSECodec.decompressFramed(corrupted))
    }

    func testInvalidMagicUnsupportedVersionAndBombGuard() throws {
        let valid = try LZFSECodec.compressFramed(Data(repeating: 0x41, count: 256))

        var badMagic = valid
        badMagic[0] = 0x00
        XCTAssertThrowsError(try LZFSECodec.decompressFramed(badMagic)) { error in
            XCTAssertEqual(error as? OpenStarQRError, .invalidMagicHeader)
        }

        var badVersion = valid
        badVersion[4] = 99
        XCTAssertThrowsError(try LZFSECodec.decompressFramed(badVersion)) { error in
            XCTAssertEqual(error as? OpenStarQRError, .unsupportedVersion(99))
        }

        // Declared 2 MiB size exceeding 1 MiB limit triggers guard before allocating
        var bomb = valid
        bomb[6] = 0x00
        bomb[7] = 0x20
        bomb[8] = 0x00
        bomb[9] = 0x00
        XCTAssertThrowsError(try LZFSECodec.decompressFramed(bomb, maxOutputBytes: 1_048_576)) { error in
            XCTAssertEqual(
                error as? OpenStarQRError,
                .payloadExceedsDecompressionLimit(declaredBytes: 2_097_152, limit: 1_048_576)
            )
        }
    }
}
