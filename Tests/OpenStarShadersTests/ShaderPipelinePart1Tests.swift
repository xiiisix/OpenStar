import XCTest
import Metal
import OpenStarCore
import OpenStarMetal
@testable import OpenStarShaders

final class ShaderPipelinePart1Tests: XCTestCase {
    func testAll19EffectsExecuteCleanlyAndIntegrateWithCompositor() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal GPU available on this host.")
        }

        let context = try MetalDeviceContext(device: device)
        let pipeline = try OpenStarEffectPipeline(deviceContext: context)
        XCTAssertEqual(pipeline.supportedEffects.count, 50)
        XCTAssertTrue(Set(OpenStarEffectPipeline.part1EffectIDs).isSubset(of: pipeline.supportedEffects))

        let width = 32
        let height = 32
        let inputTex = try makeSplitLeftRightTexture(device: device, width: width, height: height)
        let auxTex = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 40, g: 180, b: 255, a: 255)
        let outputTex = try makeSharedTargetTexture(device: device, width: width, height: height)

        // Exercise all 19 effects
        for effectID in OpenStarEffectPipeline.part1EffectIDs {
            var fx = EffectCatalog.makeInstance(of: effectID)
            if effectID == .liquifyMesh {
                var mesh = LiquifyMeshDisplacement(columns: 8, rows: 8)
                LiquifyMeshController.applySmudgeStroke(
                    on: &mesh,
                    from: NormalizedPoint(x: 0.5, y: 0.5),
                    to: NormalizedPoint(x: 0.7, y: 0.5),
                    radius: 0.3,
                    strength: 0.8
                )
                fx.liquifyMesh = mesh
            }

            let aux: [String: any MTLTexture] = [
                "front": inputTex,
                "back": auxTex,
                "left": auxTex,
                "right": auxTex,
                "top": auxTex,
                "bottom": auxTex,
                "backface": auxTex
            ]

            // Run 3 consecutive frames so temporal history ring effects accumulate frames
            for frameIndex in 0..<3 {
                guard let cmd = context.commandQueue.makeCommandBuffer() else {
                    return XCTFail("Could not allocate command buffer.")
                }
                try pipeline.apply(
                    effect: fx,
                    input: inputTex,
                    output: outputTex,
                    time: MediaTime(frameIndex: Int64(frameIndex), frameRate: .fps30),
                    commandBuffer: cmd,
                    auxiliaryTextures: aux
                )
                cmd.commit()
                cmd.waitUntilCompleted()
                XCTAssertNil(cmd.error, "Metal error for effect \(effectID.rawValue) frame \(frameIndex)")
            }
        }

        // Verify Effect #18 (mirrorH) mirrors left red pixels onto right half
        var mirrorFX = EffectCatalog.makeInstance(of: .mirrorKaleidoscope)
        mirrorFX.parameters["mode"] = AnimatableProperty(baseValue: .enumOption("mirrorH"))
        guard let mirrorCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(
            effect: mirrorFX,
            input: inputTex,
            output: outputTex,
            time: .zero,
            commandBuffer: mirrorCmd,
            auxiliaryTextures: [:]
        )
        mirrorCmd.commit()
        mirrorCmd.waitUntilCompleted()
        let rightSidePixel = readPixelBGRA(outputTex, x: width - 4, y: height / 2)
        XCTAssertEqual(Int(rightSidePixel.r), 255, accuracy: 4)
        XCTAssertEqual(Int(rightSidePixel.b), 0, accuracy: 4)

        // Verify Effect #16 (perspectiveCornerPin) clips corners outside pinned inset quad to transparent
        var pinFX = EffectCatalog.makeInstance(of: .perspectiveCornerPin)
        pinFX.parameters["topLeft"] = AnimatableProperty(baseValue: .point2D(NormalizedPoint(x: 0.25, y: 0.25)))
        pinFX.parameters["topRight"] = AnimatableProperty(baseValue: .point2D(NormalizedPoint(x: 0.75, y: 0.25)))
        pinFX.parameters["bottomLeft"] = AnimatableProperty(baseValue: .point2D(NormalizedPoint(x: 0.25, y: 0.75)))
        pinFX.parameters["bottomRight"] = AnimatableProperty(baseValue: .point2D(NormalizedPoint(x: 0.75, y: 0.75)))
        guard let pinCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(
            effect: pinFX,
            input: inputTex,
            output: outputTex,
            time: .zero,
            commandBuffer: pinCmd,
            auxiliaryTextures: [:]
        )
        pinCmd.commit()
        pinCmd.waitUntilCompleted()
        let outsidePixel = readPixelBGRA(outputTex, x: 1, y: 1)
        XCTAssertEqual(outsidePixel.a, 0)

        // Verify integration with MetalCompositorEngine via EffectRenderHook
        let compositor = MetalCompositorEngine(context: context, effectRenderHook: pipeline)
        let layer = Layer(
            name: "FX Layer",
            kind: .liveCamera,
            effects: [EffectCatalog.makeInstance(of: .motionTile), mirrorFX]
        )
        let comp = MultiLayerComposition(layers: [layer])
        let canvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: width, height: height),
            backgroundFill: .solidColor(.black)
        )
        guard let compCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try compositor.render(
            composition: comp,
            canvas: canvas,
            at: .zero,
            sources: LayerTextureSource(texturesByLayerID: [layer.id: inputTex]),
            targetTexture: outputTex,
            commandBuffer: compCmd
        )
        compCmd.commit()
        compCmd.waitUntilCompleted()
        XCTAssertNil(compCmd.error)
    }

    // MARK: - Helpers

    /// Left half solid Red (255, 0, 0, 255), right half solid Blue (0, 0, 255, 255).
    private func makeSplitLeftRightTexture(device: any MTLDevice, width: Int, height: Int) throws -> any MTLTexture {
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
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let isLeft = x < (width / 2)
                bytes[idx] = isLeft ? 0 : 255     // B
                bytes[idx + 1] = 0                // G
                bytes[idx + 2] = isLeft ? 255 : 0 // R
                bytes[idx + 3] = 255              // A
            }
        }
        tex.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: bytes,
            bytesPerRow: width * 4
        )
        return tex
    }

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

    private func makeSharedTargetTexture(device: any MTLDevice, width: Int, height: Int) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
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
