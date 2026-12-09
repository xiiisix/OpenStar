@preconcurrency import CoreVideo
import Foundation
import Metal
import XCTest
import OpenStarCore
import OpenStarMetal
import OpenStarQR
import OpenStarStudio

final class CameraAndStopMotionTests: XCTestCase {

    func testStopMotionAndSpeedControllerMath() {
        var controller = StopMotionAndSpeedController(
            settings: CameraCaptureSettings(speedPreset: .slow0_5x, autoStopAtSectionEnd: true),
            sectionLimitDuration: MediaTime(seconds: 2.0)
        )

        // Shooting 0.5x slow-mo requires playing guide audio at 2.0x speed
        XCTAssertEqual(controller.recordingGuideAudioRate, 2.0, accuracy: 1e-6)

        controller.settings.speedPreset = .fast2x
        XCTAssertEqual(controller.recordingGuideAudioRate, 0.5, accuracy: 1e-6)

        controller.settings.speedPreset = .normal1x
        XCTAssertEqual(controller.recordingGuideAudioRate, 1.0, accuracy: 1e-6)

        // Stop-motion capture and undo
        controller.recordStopMotionFrame(at: .fps30)
        controller.recordStopMotionFrame(at: .fps30)
        XCTAssertEqual(controller.capturedStopMotionFrames, 2)
        XCTAssertEqual(controller.elapsedCaptureSeconds, 2.0 / 30.0, accuracy: 1e-4)

        XCTAssertTrue(controller.undoLastStopMotionFrame(at: .fps30))
        XCTAssertEqual(controller.capturedStopMotionFrames, 1)

        controller.resetTake()
        XCTAssertEqual(controller.capturedStopMotionFrames, 0)
        XCTAssertEqual(controller.elapsedCaptureSeconds, 0.0, accuracy: 1e-6)

        // Continuous capture auto-stop at section end
        XCTAssertFalse(controller.advanceContinuousCapture(byDeltaSeconds: 1.2))
        XCTAssertTrue(controller.advanceContinuousCapture(byDeltaSeconds: 0.9))
    }

    func testLiveCameraProcessPixelBufferThroughMetalEffectChain() throws {
        let stack = try OpenStarRenderStack()

        var invertFX = EffectCatalog.makeInstance(of: .invertSolarizePosterize)
        invertFX.parameters["mode"] = AnimatableProperty(baseValue: .enumOption("invert"))

        let camera = LiveCameraCaptureEngine(
            renderStack: stack,
            initialSettings: CameraCaptureSettings(
                stopMotionEnabled: true,
                liveEffectChain: [invertFX]
            )
        )

        let width = 64
        let height = 64
        let attrs: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        var pbOut: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pbOut
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(pbOut)

        // Fill CVPixelBuffer with solid BGRA (B=200, G=80, R=40, A=255)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            let raw = base.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                let row = raw.advanced(by: y * bytesPerRow)
                for x in 0..<width {
                    row[x * 4 + 0] = 200 // B
                    row[x * 4 + 1] = 80  // G
                    row[x * 4 + 2] = 40  // R
                    row[x * 4 + 3] = 255 // A
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

        let outputTexture = try camera.processLivePixelBuffer(pixelBuffer, at: .zero)
        XCTAssertEqual(outputTexture.width, width)
        XCTAssertEqual(outputTexture.height, height)

        camera.captureOnionSkinReference(outputTexture)

        // Blit GPU output into a CPU-readable staging texture to assert RGB inversion
        let readDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        readDesc.storageMode = .shared
        readDesc.usage = [.shaderRead]
        let readback = try XCTUnwrap(stack.deviceContext.device.makeTexture(descriptor: readDesc))
        let cmd = try XCTUnwrap(stack.deviceContext.commandQueue.makeCommandBuffer())
        let blit = try XCTUnwrap(cmd.makeBlitCommandEncoder())
        blit.copy(
            from: outputTexture,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: readback,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        var centerBGRA = [UInt8](repeating: 0, count: 4)
        readback.getBytes(
            &centerBGRA,
            bytesPerRow: width * 4,
            from: MTLRegionMake2D(width / 2, height / 2, 1, 1),
            mipmapLevel: 0
        )

        // Inverted (B=200, G=80, R=40) -> approx (B=55, G=175, R=215)
        XCTAssertLessThan(abs(Int(centerBGRA[0]) - 55), 10)
        XCTAssertLessThan(abs(Int(centerBGRA[1]) - 175), 10)
        XCTAssertLessThan(abs(Int(centerBGRA[2]) - 215), 10)
        XCTAssertEqual(centerBGRA[3], 255)
    }

    func testLiveCameraQRScanDispatchRoundTrip() throws {
        let stack = try OpenStarRenderStack()
        let camera = LiveCameraCaptureEngine(renderStack: stack)

        let preset = OpenStarQRPreset.effectChain(
            name: "Neon Velocity FX",
            author: "OpenStar QA",
            effects: [
                EffectCatalog.makeInstance(of: .cameraShake),
                EffectCatalog.makeInstance(of: .dualKawaseGlow)
            ]
        )
        let encoded = try QRCodeCodec.encode(preset)

        let decoded = camera.decodeAndDispatchQRString(encoded.qrString)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.name, "Neon Velocity FX")
        XCTAssertEqual(decoded?.metadata.effectCount, 2)

        // Invalid QR payload returns nil gracefully
        XCTAssertNil(camera.decodeAndDispatchQRString("https://example.com/not-openstar"))
    }
}
