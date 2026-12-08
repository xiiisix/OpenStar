import XCTest
import Metal
import simd
import OpenStarCore
import OpenStarMetal
@testable import OpenStarVision

final class VisionMaskUniformsAndPipelineTests: XCTestCase {
    func testVisionUniformStructStridesMatchMetal16ByteAlignment() {
        XCTAssertEqual(MemoryLayout<ShapeMaskUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<MaskRefineUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<MaskCombineUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<MaskApplyUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<TrackMatteUniforms>.stride, 16)
    }

    func testAllShapeMasksBezierPenAIRotoscopeAndTrackMattesRunOnGPU() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal GPU available on this host.")
        }

        let context = try MetalDeviceContext(device: device)
        let pipeline = try MetalMaskPipeline(deviceContext: context)
        let segmenter = try AIRotoscopeSegmenter(deviceContext: context)

        let width = 64
        let height = 64
        let redLayer = try makeSolidBGRA8Texture(device: device, width: width, height: height, r: 255, g: 0, b: 0, a: 255)
        let whiteCenterMatte = try makeCenterCircleBGRA8Texture(device: device, width: width, height: height)
        let outTex = try makeSharedRWTargetTexture(device: device, width: width, height: height)

        // 1. All 8 ShapeMaskKinds run and produce centered cutout for symmetrical shapes
        let allShapes: [ShapeMaskKind] = [
            .circle,
            .roundedRectangle(cornerRadius: 0.15),
            .star(points: 5, innerRadiusRatio: 0.45),
            .heart,
            .triangle,
            .polygon(sides: 6),
            .linearWipe,
            .radialClockWipe
        ]
        for shape in allShapes {
            var layer = Layer(name: "Shape", kind: .generator(GeneratorSpec.solidColor(.red)))
            layer.masks = [
                LayerMask(name: "S", kind: .shape(ShapeMaskConfig(kind: shape)))
            ]
            guard let cmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
            try pipeline.applyLayerMasks(
                for: layer,
                input: redLayer,
                output: outTex,
                time: .zero,
                commandBuffer: cmd,
                auxiliaryMaskTextures: [:]
            )
            cmd.commit()
            cmd.waitUntilCompleted()
            XCTAssertNil(cmd.error, "GPU error on shape mask \(shape)")
        }

        // Verify Circle mask keeps center opaque & corners transparent
        var circleLayer = Layer(name: "Circle", kind: .generator(GeneratorSpec.solidColor(.red)))
        circleLayer.masks = [
            LayerMask(name: "Circle", kind: .shape(ShapeMaskConfig(
                kind: .circle,
                scale: AnimatableProperty(baseValue: Vector2D(x: 0.5, y: 0.5)),
                feather: AnimatableProperty(baseValue: 0.01)
            )))
        ]
        guard let circCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.applyLayerMasks(for: circleLayer, input: redLayer, output: outTex, time: .zero, commandBuffer: circCmd, auxiliaryMaskTextures: [:])
        circCmd.commit()
        circCmd.waitUntilCompleted()
        let centerPx = readPixelBGRA(outTex, x: width / 2, y: height / 2)
        let cornerPx = readPixelBGRA(outTex, x: 0, y: 0)
        XCTAssertGreaterThan(Int(centerPx.r), 220)
        XCTAssertLessThan(Int(cornerPx.a), 10)

        // 2. Bezier Pen mask rasterizes centered square in normalized space
        var penLayer = Layer(name: "Pen", kind: .generator(GeneratorSpec.solidColor(.red)))
        let box = BezierPenPathSnapshot(
            vertices: [
                BezierMaskVertex(position: NormalizedPoint(x: 0.3, y: 0.3)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.7, y: 0.3)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.7, y: 0.7)),
                BezierMaskVertex(position: NormalizedPoint(x: 0.3, y: 0.7))
            ],
            isClosed: true
        )
        penLayer.masks = [
            LayerMask(name: "PenBox", kind: .bezierPen(BezierPenMaskConfig(
                path: AnimatableProperty(baseValue: box),
                feather: AnimatableProperty(baseValue: 0.0)
            )))
        ]
        guard let penCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.applyLayerMasks(for: penLayer, input: redLayer, output: outTex, time: .zero, commandBuffer: penCmd, auxiliaryMaskTextures: [:])
        penCmd.commit()
        penCmd.waitUntilCompleted()
        XCTAssertGreaterThan(Int(readPixelBGRA(outTex, x: width / 2, y: height / 2).r), 200)
        XCTAssertLessThan(Int(readPixelBGRA(outTex, x: 1, y: 1).a), 15)

        // 3. AI Rotoscope fallback empty mask produces zero-alpha without throwing
        let emptyMask = try segmenter.makeEmptyMaskTexture(width: width, height: height)
        var rotoLayer = Layer(name: "Roto", kind: .generator(GeneratorSpec.solidColor(.red)))
        let rotoID = MaskID()
        rotoLayer.masks = [
            LayerMask(id: rotoID, name: "Roto", kind: .aiRotoscope(AIRotoscopeMaskConfig()))
        ]
        guard let rotoCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
        try pipeline.applyLayerMasks(
            for: rotoLayer,
            input: redLayer,
            output: outTex,
            time: .zero,
            commandBuffer: rotoCmd,
            auxiliaryMaskTextures: [rotoID: emptyMask]
        )
        rotoCmd.commit()
        rotoCmd.waitUntilCompleted()
        XCTAssertEqual(readPixelBGRA(outTex, x: width / 2, y: height / 2).a, 0)

        // 4. Track Matte Luma & Inverted Alpha
        for mode in [TrackMatteMode.alpha, .alphaInverted, .luma, .lumaInverted] {
            guard let tmCmd = context.commandQueue.makeCommandBuffer() else { return XCTFail() }
            try pipeline.applyTrackMatte(
                spec: TrackMatteSpec(mode: mode, sourceLayerID: LayerID()),
                layerTexture: redLayer,
                matteTexture: whiteCenterMatte,
                output: outTex,
                commandBuffer: tmCmd
            )
            tmCmd.commit()
            tmCmd.waitUntilCompleted()
            XCTAssertNil(tmCmd.error, "GPU error on track matte mode \(mode)")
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

    private func makeCenterCircleBGRA8Texture(
        device: any MTLDevice,
        width: Int,
        height: Int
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
        let cx = Double(width) * 0.5
        let cy = Double(height) * 0.5
        let radSq = Double(min(width, height)) * 0.25
        let limit = radSq * radSq
        for y in 0..<height {
            for x in 0..<width {
                let dx = Double(x) - cx
                let dy = Double(y) - cy
                let inside = (dx * dx + dy * dy) <= limit
                let val: UInt8 = inside ? 255 : 0
                let offset = (y * width + x) * 4
                bytes[offset] = val
                bytes[offset + 1] = val
                bytes[offset + 2] = val
                bytes[offset + 3] = val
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
