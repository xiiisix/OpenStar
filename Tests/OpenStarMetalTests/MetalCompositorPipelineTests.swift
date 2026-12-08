import XCTest
import Metal
import OpenStarCore
@testable import OpenStarMetal

final class MetalCompositorPipelineTests: XCTestCase {
    func testUniformStructStridesMatchMetal16ByteAlignment() {
        XCTAssertEqual(MemoryLayout<BackgroundUniforms>.stride, 224)
        XCTAssertEqual(MemoryLayout<GeneratorUniforms>.stride, 96)
        XCTAssertEqual(MemoryLayout<LayerVertexUniforms>.stride, 96)
        XCTAssertEqual(MemoryLayout<LayerFragmentUniforms>.stride, 64)
        XCTAssertEqual(MemoryLayout<BlendCompositeUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<NV12ConversionUniforms>.stride, 16)

        XCTAssertEqual(Set(BlendMode.allCases.map(\.metalIndex)).count, BlendMode.allCases.count)
    }

    func testBaselineEasingEvaluatorSupportsOvershootAndHold() {
        let eval = BaselineEasingEvaluator()
        XCTAssertEqual(eval.evaluate(easing: .linear, t: 0.37), 0.37, accuracy: 1e-6)
        XCTAssertEqual(eval.evaluate(easing: .stepHold, t: 0.99), 0.0, accuracy: 1e-6)
        XCTAssertEqual(eval.evaluate(easing: .stepHold, t: 1.0), 1.0, accuracy: 1e-6)

        let overshoot = CubicBezierCurve(x1: 0.34, y1: 1.45, x2: 0.64, y2: 1.0)
        let peak = eval.evaluate(easing: .cubicBezier(overshoot), t: 0.6)
        XCTAssertGreaterThan(peak, 1.0, "Overshoot Bezier curve should exceed 1.0")
    }

    func testMetalShadersCompileAndRenderAllBlendModesAndKeyers() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal GPU available on this host.")
        }

        let context = try MetalDeviceContext(device: device)
        let engine = MetalCompositorEngine(context: context)

        let width = 32
        let height = 32
        let canvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: width, height: height),
            frameRate: .fps60,
            backgroundFill: .solidColor(ColorRGBA(r: 0.8, g: 0.2, b: 0.4, a: 1.0))
        )

        let srcTex = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 128, g: 255, b: 64, a: 255)
        let targetTex = try makeReadableBGRA8Target(device: device, width: width, height: height)

        // Verify all 26 BlendModes execute cleanly without shader/pipeline failures
        for mode in BlendMode.allCases {
            let layer = Layer(
                name: mode.displayName,
                zIndex: 0,
                kind: .liveCamera,
                blendMode: mode
            )
            let comp = MultiLayerComposition(layers: [layer])
            let sources = LayerTextureSource(texturesByLayerID: [layer.id: srcTex])

            guard let cmd = context.commandQueue.makeCommandBuffer() else {
                return XCTFail("Failed to allocate MTLCommandBuffer")
            }
            try engine.render(
                composition: comp,
                canvas: canvas,
                at: .zero,
                sources: sources,
                targetTexture: targetTex,
                commandBuffer: cmd
            )
            cmd.commit()
            cmd.waitUntilCompleted()
            XCTAssertNil(cmd.error, "GPU error on blend mode \(mode.rawValue)")
        }

        // Verify Multiply pixel math: dst=(1.0, 0.5, 0.0, 1.0) * src=(0.5, 1.0, 1.0, 1.0) = (0.5, 0.5, 0.0, 1.0)
        let orangeCanvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: width, height: height),
            backgroundFill: .solidColor(ColorRGBA(r: 1.0, g: 0.5, b: 0.0, a: 1.0))
        )
        let halfRedSrc = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 128, g: 255, b: 255, a: 255)
        let multiplyLayer = Layer(name: "Multiply", kind: .liveCamera, blendMode: .multiply)
        guard let mulCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try engine.render(
            composition: MultiLayerComposition(layers: [multiplyLayer]),
            canvas: orangeCanvas,
            at: .zero,
            sources: LayerTextureSource(texturesByLayerID: [multiplyLayer.id: halfRedSrc]),
            targetTexture: targetTex,
            commandBuffer: mulCmd
        )
        mulCmd.commit()
        mulCmd.waitUntilCompleted()

        let mulPixel = readCenterPixelBGRA(targetTex)
        XCTAssertEqual(Int(mulPixel.r), 128, accuracy: 4)
        XCTAssertEqual(Int(mulPixel.g), 128, accuracy: 4)
        XCTAssertEqual(Int(mulPixel.b), 0, accuracy: 4)

        // Verify Chroma Key removes solid bright green foreground revealing solid red background
        let redCanvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: width, height: height),
            backgroundFill: .solidColor(.red)
        )
        let greenScreenSrc = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 0, g: 255, b: 0, a: 255)
        let chromaLayer = Layer(
            name: "GreenScreen",
            kind: .liveCamera,
            blendMode: .chromaKey,
            chromaKey: ChromaKeyConfig(keyColor: .green)
        )
        guard let keyCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try engine.render(
            composition: MultiLayerComposition(layers: [chromaLayer]),
            canvas: redCanvas,
            at: .zero,
            sources: LayerTextureSource(texturesByLayerID: [chromaLayer.id: greenScreenSrc]),
            targetTexture: targetTex,
            commandBuffer: keyCmd
        )
        keyCmd.commit()
        keyCmd.waitUntilCompleted()

        let keyPixel = readCenterPixelBGRA(targetTex)
        XCTAssertEqual(Int(keyPixel.r), 255, accuracy: 4)
        XCTAssertEqual(Int(keyPixel.g), 0, accuracy: 4)
        XCTAssertEqual(Int(keyPixel.b), 0, accuracy: 4)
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

    private func makeReadableBGRA8Target(device: any MTLDevice, width: Int, height: Int) throws -> any MTLTexture {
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

    private func readCenterPixelBGRA(_ texture: any MTLTexture) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        var pixel = [UInt8](repeating: 0, count: 4)
        texture.getBytes(
            &pixel,
            bytesPerRow: texture.width * 4,
            from: MTLRegionMake2D(texture.width / 2, texture.height / 2, 1, 1),
            mipmapLevel: 0
        )
        return (r: pixel[2], g: pixel[1], b: pixel[0], a: pixel[3])
    }
}
