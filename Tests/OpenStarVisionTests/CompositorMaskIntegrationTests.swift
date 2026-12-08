import XCTest
import Metal
import OpenStarCore
import OpenStarMetal
@testable import OpenStarVision

final class CompositorMaskIntegrationTests: XCTestCase {
    func testMetalCompositorWithMaskHookAndHiddenTrackMatteLayerCompositesCleanly() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal GPU available on this host.")
        }

        let context = try MetalDeviceContext(device: device)
        let maskHook = try MetalMaskPipeline(deviceContext: context)
        let compositor = MetalCompositorEngine(
            context: context,
            maskRenderHook: maskHook
        )

        // Hidden upper Track Matte layer (white center circle on transparent black)
        let matteLayer = Layer(
            name: "Hidden Circle Matte",
            zIndex: 2,
            isVisible: false,
            kind: .generator(.shape(kind: .circle, fillColor: .white, strokeColor: nil, strokeWidth: 0.0)),
            transform: Transform3D(
                scaleX: AnimatableProperty(baseValue: 0.5),
                scaleY: AnimatableProperty(baseValue: 0.5)
            )
        )

        // Visible masked subject layer using upper matte layer's alpha + a Shape SDF mask
        var subjectLayer = Layer(
            name: "Red Masked Subject",
            zIndex: 1,
            isVisible: true,
            kind: .generator(.solidColor(.red)),
            trackMatte: TrackMatteSpec(mode: .alpha, sourceLayerID: matteLayer.id)
        )
        subjectLayer.masks = [
            LayerMask(name: "Wide Box", kind: .shape(ShapeMaskConfig(
                kind: .roundedRectangle(cornerRadius: 0.05),
                scale: AnimatableProperty(baseValue: Vector2D(x: 0.9, y: 0.9))
            )))
        ]

        let composition = MultiLayerComposition(
            name: "Mask + Matte Test",
            duration: MediaTime(seconds: 2.0),
            layers: [subjectLayer, matteLayer]
        )
        let canvas = CanvasSettings(
            aspectRatio: .square1x1,
            resolution: PixelSize(width: 64, height: 64),
            frameRate: .fps30,
            backgroundFill: .solidColor(.black)
        )

        let outDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: 64,
            height: 64,
            mipmapped: false
        )
        outDesc.usage = [.renderTarget, .shaderRead]
        outDesc.storageMode = .shared
        guard let outputTex = device.makeTexture(descriptor: outDesc),
              let cmd = context.commandQueue.makeCommandBuffer() else {
            return XCTFail("Failed to create output texture or command buffer.")
        }

        try compositor.render(
            composition: composition,
            canvas: canvas,
            at: .zero,
            sources: LayerTextureSource(),
            targetTexture: outputTex,
            commandBuffer: cmd
        )
        cmd.commit()
        cmd.waitUntilCompleted()
        XCTAssertNil(cmd.error)

        let center = readPixelBGRA(outputTex, x: 32, y: 32)
        let corner = readPixelBGRA(outputTex, x: 1, y: 1)
        XCTAssertGreaterThan(Int(center.r), 200)
        XCTAssertLessThan(Int(corner.r), 20)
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
