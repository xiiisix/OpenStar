import XCTest
import Metal
import simd
import OpenStarCore
import OpenStarMetal
@testable import OpenStarMotion

final class OpticalFlowAndTransitionsTests: XCTestCase {
    func testMotionUniformStructStridesMatchMetal16ByteAlignment() {
        XCTAssertEqual(MemoryLayout<FrameBlendUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<OpticalFlowWarpUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<ClipTransitionUniforms>.stride, 48)
    }

    func testAll9TransitionsAndOpticalFlowShadersExecuteOnGPU() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal GPU available on this host.")
        }

        let context = try MetalDeviceContext(device: device)
        let transitionRenderer = try MetalTransitionRenderer(deviceContext: context)
        let flowInterpolator = try OpticalFlowInterpolator(deviceContext: context)

        let width = 32
        let height = 32
        let texRed = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 255, g: 0, b: 0, a: 255)
        let texBlue = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 0, g: 0, b: 255, a: 255)
        let outTex = try makeSharedRWTargetTexture(device: device, width: width, height: height)

        let allKinds: [TransitionKind] = [
            .crossfade,
            .dipToBlack,
            .dipToWhite,
            .directionalWipe(angleDegrees: 0.0),
            .slidePush(angleDegrees: 0.0),
            .zoomBlurWhip,
            .spinWhip(clockwise: true),
            .cubeFlip3D(axis: .horizontal),
            .flashCut(color: .white)
        ]

        for kind in allKinds {
            let transition = ClipTransition(kind: kind, duration: MediaTime(seconds: 0.4), easing: .linear)
            for p in [0.0, 0.25, 0.5, 0.75, 1.0] {
                guard let cmd = context.commandQueue.makeCommandBuffer() else {
                    return XCTFail("Failed to allocate MTLCommandBuffer")
                }
                try transitionRenderer.render(
                    transition: transition,
                    outgoing: texRed,
                    incoming: texBlue,
                    output: outTex,
                    rawProgress: p,
                    commandBuffer: cmd
                )
                cmd.commit()
                cmd.waitUntilCompleted()
                XCTAssertNil(cmd.error, "GPU error in transition \(kind) at p=\(p)")
            }
        }

        // Crossfade midpoint produces equal Red + Blue (~128, 0, 128)
        guard let crossCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try transitionRenderer.render(
            transition: ClipTransition(kind: .crossfade, easing: .linear),
            outgoing: texRed,
            incoming: texBlue,
            output: outTex,
            rawProgress: 0.5,
            commandBuffer: crossCmd
        )
        crossCmd.commit()
        crossCmd.waitUntilCompleted()
        let midPx = readPixelBGRA(outTex, x: width / 2, y: height / 2)
        XCTAssertEqual(Int(midPx.r), 128, accuracy: 4)
        XCTAssertEqual(Int(midPx.b), 128, accuracy: 4)

        // Dip to black midpoint turns dark (~0, 0, 0)
        guard let dipCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try transitionRenderer.render(
            transition: ClipTransition(kind: .dipToBlack, easing: .linear),
            outgoing: texRed,
            incoming: texBlue,
            output: outTex,
            rawProgress: 0.5,
            commandBuffer: dipCmd
        )
        dipCmd.commit()
        dipCmd.waitUntilCompleted()
        let dipPx = readPixelBGRA(outTex, x: width / 2, y: height / 2)
        XCTAssertLessThan(Int(dipPx.r), 8)
        XCTAssertLessThan(Int(dipPx.b), 8)

        // Optical Flow bidirectional warp with synthetic RG32Float zero motion vectors behaves cleanly
        let zeroFlow = try makeFlowTexture(device: device, width: width, height: height, vx: 0.0, vy: 0.0)
        for mode in [FrameInterpolationMode.nearest, .frameBlend, .opticalFlow] {
            guard let flowCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
            try flowInterpolator.interpolateTextures(
                frameA: texRed,
                frameB: texBlue,
                flowForward: zeroFlow,
                flowBackward: zeroFlow,
                alpha: 0.5,
                mode: mode,
                output: outTex,
                commandBuffer: flowCmd
            )
            flowCmd.commit()
            flowCmd.waitUntilCompleted()
            XCTAssertNil(flowCmd.error, "GPU error in optical flow mode \(mode)")
        }
    }

    // MARK: - Helpers

    private func makeSolidBGRA8Texture(
        device: any MTLDevice,
        width: Int,
        height: Int,
        r: UInt8,
        g: UInt8,
        b: UInt8,
        a: UInt8
    ) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = b
            bytes[i + 1] = g
            bytes[i + 2] = r
            bytes[i + 3] = a
        }
        tex.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: bytes,
            bytesPerRow: width * 4
        )
        return tex
    }

    private func makeFlowTexture(
        device: any MTLDevice,
        width: Int,
        height: Int,
        vx: Float,
        vy: Float
    ) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rg32Float,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }
        var floats = [Float](repeating: 0, count: width * height * 2)
        for i in stride(from: 0, to: floats.count, by: 2) {
            floats[i] = vx
            floats[i + 1] = vy
        }
        tex.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: floats,
            bytesPerRow: width * MemoryLayout<Float>.stride * 2
        )
        return tex
    }

    private func makeSharedRWTargetTexture(device: any MTLDevice, width: Int, height: Int) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: width, height: height)
        }
        return tex
    }

    private func readPixelBGRA(_ texture: any MTLTexture, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        var pixel = [UInt8](repeating: 0, count: 4)
        texture.getBytes(
            &pixel,
            bytesPerRow: texture.width * 4,
            from: MTLRegionMake2D(x, y, 1, 1),
            mipmapLevel: 0
        )
        return (r: pixel[2], g: pixel[1], b: pixel[0], a: pixel[3])
    }
}
