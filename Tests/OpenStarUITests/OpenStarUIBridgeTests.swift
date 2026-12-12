import Foundation
import UIKit
import XCTest
import OpenStarCore
import OpenStarFFmpeg
import OpenStarQR
import OpenStarStudio
@testable import OpenStarUI

final class OpenStarUIBridgeTests: XCTestCase {

    func testBundledVideoStarUIAssetsPresentInBundle() {
        let bundle = OpenStarEditorView.resourceBundle
        XCTAssertNotNil(bundle.url(forResource: "index", withExtension: "html", subdirectory: "Editor"))
        XCTAssertNotNil(bundle.url(forResource: "editor", withExtension: "js", subdirectory: "Editor"))
        XCTAssertNotNil(bundle.url(forResource: "openstar-bridge", withExtension: "js", subdirectory: "Editor"))
        XCTAssertNotNil(bundle.url(forResource: "masking", withExtension: "js", subdirectory: "Editor"))
        XCTAssertNotNil(bundle.url(forResource: "scene-tools", withExtension: "js", subdirectory: "Editor"))
        XCTAssertNotNil(bundle.url(forResource: "wordmark", withExtension: "png", subdirectory: "Editor/assets"))
        XCTAssertNotNil(bundle.url(forResource: "controls", withExtension: "png", subdirectory: "Editor/assets"))
    }

    func testBridgeEngineInfoAnd2738EffectSearch() async throws {
        let bridge = try OpenStarWebBridge()

        let info = try await bridge.handleCommand("engineInfo", payload: [:])
        XCTAssertEqual(info["atomicShaderCount"] as? Int, 50)
        XCTAssertGreaterThanOrEqual(info["megaEffectCount"] as? Int ?? 0, 2_700)
        XCTAssertGreaterThanOrEqual(info["templateCount"] as? Int ?? 0, 60)
        XCTAssertEqual(info["ffmpegLinked"] as? Bool, true)
        XCTAssertNotEqual(info["ffmpegVersion"] as? String, "unknown")

        let search = try await bridge.handleCommand("searchEffects", payload: ["query": "glow", "limit": 25])
        let results = try XCTUnwrap(search["results"] as? [[String: Any]])
        XCTAssertFalse(results.isEmpty)
        XCTAssertLessThanOrEqual(results.count, 25)
    }

    func testBridgeLiveMetalGPUEffectRender() async throws {
        let bridge = try OpenStarWebBridge()

        // Create a solid 64x64 pixel (@1x) JPEG input frame
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format)
        let img = renderer.image { ctx in
            UIColor(red: 0.2, green: 0.4, blue: 0.85, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let jpeg = try XCTUnwrap(img.jpegData(compressionQuality: 0.9))

        let rendered = try await bridge.handleCommand("renderMetalEffect", payload: [
            "imageBase64": jpeg.base64EncodedString(),
            "effectID": EffectIdentifier.dualKawaseGlow.rawValue,
            "timeSeconds": 0.2
        ])

        let dataURL = try XCTUnwrap(rendered["dataURL"] as? String)
        XCTAssertTrue(dataURL.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertEqual(rendered["width"] as? Int, 64)
        XCTAssertEqual(rendered["height"] as? Int, 64)
        XCTAssertEqual(rendered["stageCount"] as? Int, 1)
    }

    func testBridgeQRCardExportAndImageDecodeRoundTrip() async throws {
        let bridge = try OpenStarWebBridge()

        let exported = try await bridge.handleCommand("exportQRCard", payload: [
            "name": "Neon Glow Stack",
            "effectIDs": [EffectIdentifier.dualKawaseGlow.rawValue, EffectIdentifier.rgbSplitChromatic.rawValue]
        ])
        let qrString = try XCTUnwrap(exported["qrString"] as? String)
        let pngBase64 = try XCTUnwrap(exported["pngBase64"] as? String)
        XCTAssertTrue(qrString.hasPrefix(OpenStarQRConstants.prefix))
        XCTAssertEqual(exported["effectCount"] as? Int, 2)

        // Decode from QR string
        let fromString = try await bridge.handleCommand("decodeQR", payload: ["qrString": qrString])
        XCTAssertEqual(fromString["name"] as? String, "Neon Glow Stack")
        XCTAssertEqual(fromString["effectCount"] as? Int, 2)

        // Decode directly from rendered QR card PNG image via QRImageScanner
        let fromImage = try await bridge.handleCommand("decodeQR", payload: ["imageBase64": pngBase64])
        XCTAssertEqual(fromImage["name"] as? String, "Neon Glow Stack")
        XCTAssertEqual(fromImage["effectCount"] as? Int, 2)

        // Template listing & QR export
        let tplList = try await bridge.handleCommand("listTemplates", payload: ["query": "zoom"])
        XCTAssertGreaterThanOrEqual(tplList["totalCount"] as? Int ?? 0, 60)
        let tplQR = try await bridge.handleCommand("exportTemplateQR", payload: ["templateID": "tpl.cam.zoom_in_punch"])
        XCTAssertTrue((tplQR["qrString"] as? String)?.hasPrefix(OpenStarQRConstants.prefix) == true)
    }

    func testBridgeFFmpegMKVToIOSMP4TranscodeAndCachePurge() async throws {
        let bridge = try OpenStarWebBridge()

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenStarUITranscode_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Synthesize a .mkv video via FFmpeg and confirm ensureIOSCompatibleVideo converts it to .mp4
        let mkvURL = tempDir.appendingPathComponent("clip.mkv")
        let synth = FFmpegCommandBuilder()
            .lavfiInput("testsrc=duration=0.3:size=160x160:rate=24")
            .videoCodec(.mpeg4)
            .pixelFormat("yuv420p")
            .output(mkvURL)
        try await FFmpegEngine.runChecked(synth)

        let mkvBytes = try Data(contentsOf: mkvURL)
        let converted = try await bridge.ensureIOSCompatibleVideo(mkvBytes, named: "clip.mkv")
        XCTAssertTrue(converted.fileName.hasSuffix(".mp4"))
        XCTAssertGreaterThan(converted.data.count, 500)

        let mp4URL = tempDir.appendingPathComponent("verify.mp4")
        try converted.data.write(to: mp4URL)
        let probe = try await FFmpegEngine.probe(mp4URL)
        XCTAssertEqual(probe.videoStreams.count, 1)
        XCTAssertEqual(probe.videoStreams.first?.width, 160)

        let purged = try await bridge.handleCommand("purgeCaches", payload: [:])
        XCTAssertEqual(purged["purged"] as? Bool, true)
    }

    func testBridge3DStudioAndAssetPacksAndBundledLUTOnMetalGPU() async throws {
        let bridge = try OpenStarWebBridge()

        let list3D = try await bridge.handleCommand("list3DShapes", payload: [:])
        let shapes = try XCTUnwrap(list3D["shapes"] as? [[String: Any]])
        XCTAssertEqual(shapes.count, 24)

        let rendered3D = try await bridge.handleCommand("render3DObject", payload: [
            "shape": "heart3D",
            "renderMode": 3,
            "width": 128,
            "height": 128
        ])
        XCTAssertTrue((rendered3D["dataURL"] as? String)?.hasPrefix("data:image/png;base64,") == true)
        XCTAssertGreaterThan(rendered3D["triangleCount"] as? Int ?? 0, 20)

        let stickers = try await bridge.handleCommand("listAssetCatalog", payload: ["kind": "sticker", "limit": 200])
        let stickerItems = try XCTUnwrap(stickers["items"] as? [[String: Any]])
        XCTAssertEqual(stickerItems.count, 200)

        let firstStickerID = try XCTUnwrap(stickerItems.first?["id"] as? String)
        let loaded = try await bridge.handleCommand("loadAssetData", payload: ["assetID": firstStickerID])
        XCTAssertTrue((loaded["dataURL"] as? String)?.hasPrefix("data:image/png;base64,") == true)

        // Apply bundled .cube 3D LUT on Metal GPU
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let img = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { ctx in
            UIColor(red: 0.75, green: 0.35, blue: 0.25, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        let jpeg = try XCTUnwrap(img.jpegData(compressionQuality: 0.9))
        let luts = try await bridge.handleCommand("listAssetCatalog", payload: ["kind": "lut", "limit": 40])
        let lutItems = try XCTUnwrap(luts["items"] as? [[String: Any]])
        XCTAssertEqual(lutItems.count, 40)
        let lutID = try XCTUnwrap(lutItems.first?["id"] as? String)

        let graded = try await bridge.handleCommand("applyBundledLUT", payload: [
            "imageBase64": jpeg.base64EncodedString(),
            "lutID": lutID,
            "intensity": 1.0
        ])
        XCTAssertTrue((graded["dataURL"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
        XCTAssertEqual(graded["width"] as? Int, 64)
        XCTAssertEqual(graded["height"] as? Int, 64)
    }
}
