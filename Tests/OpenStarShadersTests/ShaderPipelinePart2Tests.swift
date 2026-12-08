import XCTest
import Metal
import OpenStarCore
import OpenStarMetal
@testable import OpenStarShaders

final class ShaderPipelinePart2Tests: XCTestCase {
    private let swapRedBlueCube = """
    # Test .cube LUT swapping Red and Blue channels
    TITLE "Red Blue Swap"
    DOMAIN_MIN 0.0 0.0 0.0
    DOMAIN_MAX 1.0 1.0 1.0
    LUT_3D_SIZE 2

    0.0 0.0 0.0
    0.0 0.0 1.0
    0.0 1.0 0.0
    0.0 1.0 1.0
    1.0 0.0 0.0
    1.0 0.0 1.0
    1.0 1.0 0.0
    1.0 1.0 1.0
    """

    func testAllPart2UniformStructStridesMatchMetal16ByteAlignment() {
        XCTAssertEqual(MemoryLayout<KawasePassUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<DualKawaseGlowUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<VolumetricLightRaysUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<LensFlareAnamorphicUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<RGBSplitChromaticUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<PrismSpectralUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<BeatFlashStrobeUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<ColorGradingSuiteUniforms>.stride, 64)
        XCTAssertEqual(MemoryLayout<ColorizeGradientMapUniforms>.stride, 64)
        XCTAssertEqual(MemoryLayout<SelectiveColorUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<InvertSolarizePosterizeUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<LUT3DUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<VHSAnalogTapeUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<CRTMonitorUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<DigitalGlitchUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<PixelateMosaicHexUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<HalftoneComicUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<NeonEdgeDetectUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<FilmGrainDustUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<VignetteBorderUniforms>.stride, 64)
        XCTAssertEqual(MemoryLayout<SparkleGlitterUniforms>.stride, 48)
    }

    func testAllPart3UniformStructStridesMatchMetal16ByteAlignment() {
        XCTAssertEqual(MemoryLayout<KuwaharaOilPaintUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<ThermalInfraredUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<PencilSketchUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<EmbossReliefUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<TiltShiftBlurUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<BokehBlurUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<KaleidoTunnelUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<LaserScanSweepUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<RainGlassUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<CartoonCelUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<GhostColorEchoUniforms>.stride, 64)
    }

    func testCubeLUTParserValidAndInvalidInputs() throws {
        let parsed = try CubeLUTParser.parse(swapRedBlueCube)
        XCTAssertEqual(parsed.title, "Red Blue Swap")
        XCTAssertEqual(parsed.dimension, 2)
        XCTAssertEqual(parsed.rgbValues.count, 8 * 3)
        // Entry (r=1, g=0, b=0) is index 1 -> (0, 0, 1)
        XCTAssertEqual(parsed.rgbValues[3], 0.0, accuracy: 1e-5)
        XCTAssertEqual(parsed.rgbValues[4], 0.0, accuracy: 1e-5)
        XCTAssertEqual(parsed.rgbValues[5], 1.0, accuracy: 1e-5)

        let identity = CubeLUTParser.makeIdentityLUT(dimension: 17)
        XCTAssertEqual(identity.dimension, 17)
        XCTAssertEqual(identity.rgbValues.count, 17 * 17 * 17 * 3)
        XCTAssertEqual(identity.rgbValues.prefix(3), [0.0, 0.0, 0.0])
        XCTAssertEqual(identity.rgbValues.suffix(3), [1.0, 1.0, 1.0])

        XCTAssertThrowsError(try CubeLUTParser.parse("LUT_3D_SIZE 2\n0 0 0\n")) { err in
            XCTAssertEqual(err as? CubeLUTError, .dataCountMismatch(expected: 8, actual: 1))
        }
        XCTAssertThrowsError(try CubeLUTParser.parse("LUT_3D_SIZE 100\n")) { err in
            XCTAssertEqual(err as? CubeLUTError, .unsupportedDimension(100))
        }
        XCTAssertThrowsError(try CubeLUTParser.parse("LUT_3D_SIZE 2\nbad row\n")) { err in
            guard case .invalidNumericValue = err as? CubeLUTError else {
                return XCTFail("Expected invalidNumericValue, got \(err)")
            }
        }
    }

    func testAll50EffectsCompileAndPart2AndPart3PixelBehaviorsPass() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal GPU available on this host.")
        }

        let context = try MetalDeviceContext(device: device)
        let pipeline = try OpenStarEffectPipeline(deviceContext: context)
        XCTAssertEqual(pipeline.supportedEffects.count, 50)
        XCTAssertEqual(pipeline.supportedEffects, Set(EffectIdentifier.allCases))

        let width = 32
        let height = 32
        let redInput = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 255, g: 0, b: 0, a: 255)
        let whiteInput = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 255, g: 255, b: 255, a: 255)
        let outputTex = try makeSharedRWTargetTexture(device: device, width: width, height: height)

        // Register custom .cube 3D LUT
        let lutAssetID = AssetID()
        let parsedLUT = try CubeLUTParser.parse(swapRedBlueCube)
        try pipeline.lutCache.register(assetID: lutAssetID, lut: parsedLUT)

        // Execute every Part 2 effect (#20 through #39) across 3 frames
        for effectID in OpenStarEffectPipeline.part2EffectIDs {
            var fx = EffectCatalog.makeInstance(of: effectID)
            if effectID == .lut3DImporter {
                fx.parameters["lutAsset"] = AnimatableProperty(baseValue: .lutReference(lutAssetID))
            }
            for frameIndex in 0..<3 {
                guard let cmd = context.commandQueue.makeCommandBuffer() else {
                    return XCTFail("Failed to allocate MTLCommandBuffer")
                }
                try pipeline.apply(
                    effect: fx,
                    input: redInput,
                    output: outputTex,
                    time: MediaTime(frameIndex: Int64(frameIndex), frameRate: .fps30),
                    commandBuffer: cmd,
                    auxiliaryTextures: [:]
                )
                cmd.commit()
                cmd.waitUntilCompleted()
                XCTAssertNil(cmd.error, "GPU error on Part 2 effect \(effectID.rawValue) frame \(frameIndex)")
            }
        }

        // Verify #29 Invert turns Red (255, 0, 0) -> Cyan (0, 255, 255)
        var invertFX = EffectCatalog.makeInstance(of: .invertSolarizePosterize)
        invertFX.parameters["mode"] = AnimatableProperty(baseValue: .enumOption("invert"))
        guard let invCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(effect: invertFX, input: redInput, output: outputTex, time: .zero, commandBuffer: invCmd, auxiliaryTextures: [:])
        invCmd.commit()
        invCmd.waitUntilCompleted()
        let invPx = readPixelBGRA(outputTex, x: width / 2, y: height / 2)
        XCTAssertEqual(Int(invPx.r), 0, accuracy: 4)
        XCTAssertEqual(Int(invPx.g), 255, accuracy: 4)
        XCTAssertEqual(Int(invPx.b), 255, accuracy: 4)

        // Verify #30 3D LUT swaps Red (255, 0, 0) -> Blue (0, 0, 255)
        var lutFX = EffectCatalog.makeInstance(of: .lut3DImporter)
        lutFX.parameters["lutAsset"] = AnimatableProperty(baseValue: .lutReference(lutAssetID))
        guard let lutCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(effect: lutFX, input: redInput, output: outputTex, time: .zero, commandBuffer: lutCmd, auxiliaryTextures: [:])
        lutCmd.commit()
        lutCmd.waitUntilCompleted()
        let lutPx = readPixelBGRA(outputTex, x: width / 2, y: height / 2)
        XCTAssertEqual(Int(lutPx.r), 0, accuracy: 6)
        XCTAssertEqual(Int(lutPx.g), 0, accuracy: 6)
        XCTAssertEqual(Int(lutPx.b), 255, accuracy: 6)

        // Verify #38 Vignette darkens outer corner relative to white center
        var vigFX = EffectCatalog.makeInstance(of: .vignetteBorder)
        vigFX.parameters["size"] = AnimatableProperty(baseValue: .float(0.6))
        vigFX.parameters["feather"] = AnimatableProperty(baseValue: .float(0.35))
        guard let vigCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(effect: vigFX, input: whiteInput, output: outputTex, time: .zero, commandBuffer: vigCmd, auxiliaryTextures: [:])
        vigCmd.commit()
        vigCmd.waitUntilCompleted()
        let centerPx = readPixelBGRA(outputTex, x: width / 2, y: height / 2)
        let cornerPx = readPixelBGRA(outputTex, x: 0, y: 0)
        XCTAssertGreaterThan(centerPx.r, cornerPx.r)
        XCTAssertGreaterThan(Int(centerPx.r), 220)
        XCTAssertLessThan(Int(cornerPx.r), 60)

        // Execute every Part 3 effect (#40 through #50) across 3 frames
        for effectID in OpenStarEffectPipeline.part3EffectIDs {
            let fx = EffectCatalog.makeInstance(of: effectID)
            for frameIndex in 0..<3 {
                guard let cmd = context.commandQueue.makeCommandBuffer() else {
                    return XCTFail("Failed to allocate MTLCommandBuffer")
                }
                try pipeline.apply(
                    effect: fx,
                    input: redInput,
                    output: outputTex,
                    time: MediaTime(frameIndex: Int64(frameIndex), frameRate: .fps30),
                    commandBuffer: cmd,
                    auxiliaryTextures: [:]
                )
                cmd.commit()
                cmd.waitUntilCompleted()
                XCTAssertNil(cmd.error, "GPU error on Part 3 effect \(effectID.rawValue) frame \(frameIndex)")
            }
        }

        // Verify #41 Thermal Infrared maps bright white to warm white/yellow/red instead of cold dark blue
        var thermalFX = EffectCatalog.makeInstance(of: .thermalInfrared)
        thermalFX.parameters["palette"] = AnimatableProperty(baseValue: .enumOption("ironbow"))
        guard let thermCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(effect: thermalFX, input: whiteInput, output: outputTex, time: .zero, commandBuffer: thermCmd, auxiliaryTextures: [:])
        thermCmd.commit()
        thermCmd.waitUntilCompleted()
        let thermPx = readPixelBGRA(outputTex, x: width / 2, y: height / 2)
        XCTAssertGreaterThan(Int(thermPx.r), 220)

        // Verify #49 Cartoon Cel Shader outputs non-zero saturated color for solid input
        let celFX = EffectCatalog.makeInstance(of: .cartoonCelShader)
        guard let celCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.apply(effect: celFX, input: redInput, output: outputTex, time: .zero, commandBuffer: celCmd, auxiliaryTextures: [:])
        celCmd.commit()
        celCmd.waitUntilCompleted()
        let celPx = readPixelBGRA(outputTex, x: width / 2, y: height / 2)
        XCTAssertGreaterThan(Int(celPx.r), 180)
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
