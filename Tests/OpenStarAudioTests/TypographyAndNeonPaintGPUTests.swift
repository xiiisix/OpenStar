import Metal
import XCTest
import OpenStarCore
import OpenStarMetal
@testable import OpenStarAudio

final class TypographyAndNeonPaintGPUTests: XCTestCase {
    private func makeSharedBGRA(device: any MTLDevice, width: Int = 256, height: Int = 256) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
        desc.storageMode = .shared
        return try XCTUnwrap(device.makeTexture(descriptor: desc))
    }

    private func nonZeroAlphaCount(in texture: any MTLTexture) -> Int {
        let w = texture.width
        let h = texture.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var count = 0
        for idx in stride(from: 3, to: bytes.count, by: 4) {
            if bytes[idx] > 8 { count += 1 }
        }
        return count
    }

    func testTypography3DRendererCoversAllSixAnimatorsArcExtrusionAndGradientOnGPU() throws {
        let context = try MetalDeviceContext()
        let renderer = Typography3DRenderer(device: context.device)

        for kind in TextAnimatorKind.allCases {
            let spec = TypographySpec(
                text: "OPENSTAR",
                fontName: "HelveticaNeue-Bold",
                fontSize: AnimatableProperty(baseValue: 180.0),
                fill: .gradient(GradientSpec(kind: .linear, stops: [
                    GradientStop(position: 0.0, color: .neonCyan),
                    GradientStop(position: 1.0, color: .neonMagenta)
                ])),
                outlines: [TextOutlineLayer(color: .black, width: 6.0, blurRadius: 2.0)],
                dropShadow: TextShadowSpec(),
                extrusionDepth3D: 8.0,
                arcCurvature: AnimatableProperty(baseValue: 0.35),
                perCharacterAnimators: [
                    TextCharacterAnimator(
                        kind: kind,
                        progress: AnimatableProperty(baseValue: 1.0),
                        amplitude: 1.0,
                        frequency: 2.0,
                        staggerDelaySeconds: 0.03
                    )
                ]
            )

            let target = try makeSharedBGRA(device: context.device, width: 256, height: 256)
            let cmd = try XCTUnwrap(context.commandQueue.makeCommandBuffer())
            try renderer.render(spec: spec, time: MediaTime(seconds: 0.6), into: target, commandBuffer: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()

            XCTAssertGreaterThan(
                nonZeroAlphaCount(in: target),
                200,
                "Typography3DRenderer should produce visible pixels for animator \(kind.rawValue)"
            )
        }
    }

    func testNeonPaintRendererCoversAllFourBrushStylesFrameByFrameAndEraserOnGPU() throws {
        let context = try MetalDeviceContext()
        let renderer = NeonPaintRenderer(device: context.device)

        let strokes: [PaintStroke] = PaintBrushStyle.allCases.enumerated().map { idx, style in
            let y = 0.2 + Double(idx) * 0.2
            return PaintStroke(
                brushStyle: style,
                color: .white,
                glowColor: .neonMagenta,
                glowRadius: 0.03,
                lineWidth: 0.025,
                points: [
                    PaintControlPoint(position: NormalizedPoint(x: 0.15, y: y), pressure: 0.5),
                    PaintControlPoint(position: NormalizedPoint(x: 0.50, y: y + 0.04), pressure: 1.0),
                    PaintControlPoint(position: NormalizedPoint(x: 0.85, y: y), pressure: 0.7)
                ],
                frameIndex: idx == 0 ? 5 : nil
            )
        }

        let spec = NeonPaintSpec(strokes: strokes, isFrameByFrameScribble: true)

        // Frame 5 includes all 4 strokes; Frame 6 omits the frameIndex==5 stroke
        XCTAssertEqual(NeonPaintRenderer.visibleStrokes(in: spec, at: MediaTime(frameIndex: 5, frameRate: .fps60), frameRate: .fps60).count, 4)
        XCTAssertEqual(NeonPaintRenderer.visibleStrokes(in: spec, at: MediaTime(frameIndex: 6, frameRate: .fps60), frameRate: .fps60).count, 3)

        let target = try makeSharedBGRA(device: context.device, width: 256, height: 256)
        let cmd = try XCTUnwrap(context.commandQueue.makeCommandBuffer())
        try renderer.render(spec: spec, time: MediaTime(frameIndex: 5, frameRate: .fps60), frameRate: .fps60, into: target, commandBuffer: cmd)
        cmd.commit()
        cmd.waitUntilCompleted()

        let paintedPixels = nonZeroAlphaCount(in: target)
        XCTAssertGreaterThan(paintedPixels, 500)

        // Adding a thick eraser stroke across the painted region should reduce non-zero alpha pixels
        var erasedSpec = spec
        erasedSpec.strokes.append(PaintStroke(
            brushStyle: .solid,
            lineWidth: 0.18,
            points: [
                PaintControlPoint(position: NormalizedPoint(x: 0.1, y: 0.4)),
                PaintControlPoint(position: NormalizedPoint(x: 0.9, y: 0.4))
            ],
            isEraser: true
        ))
        let erasedTarget = try makeSharedBGRA(device: context.device, width: 256, height: 256)
        let cmd2 = try XCTUnwrap(context.commandQueue.makeCommandBuffer())
        try renderer.render(spec: erasedSpec, time: MediaTime(frameIndex: 5, frameRate: .fps60), frameRate: .fps60, into: erasedTarget, commandBuffer: cmd2)
        cmd2.commit()
        cmd2.waitUntilCompleted()

        XCTAssertLessThan(nonZeroAlphaCount(in: erasedTarget), paintedPixels)
    }

    func testOverlayLayerRendererIntegratesWithMetalCompositorEngineEndToEnd() throws {
        let context = try MetalDeviceContext()
        let overlayHook = OverlayLayerRenderer(deviceContext: context)
        let compositor = MetalCompositorEngine(context: context, overlayRenderHook: overlayHook)

        let textLayer = Layer(
            name: "Title",
            zIndex: 0,
            kind: .text3D(TypographySpec(
                text: "STAR",
                fontName: "HelveticaNeue-Bold",
                fontSize: AnimatableProperty(baseValue: 220.0),
                fill: .solid(.neonCyan),
                extrusionDepth3D: 6.0
            ))
        )
        let paintLayer = Layer(
            name: "Neon Stroke",
            zIndex: 1,
            kind: .neonPaint(NeonPaintSpec(strokes: [
                PaintStroke(
                    brushStyle: .glowingNeon,
                    color: .white,
                    glowColor: .neonMagenta,
                    lineWidth: 0.03,
                    points: [
                        PaintControlPoint(position: NormalizedPoint(x: 0.2, y: 0.7)),
                        PaintControlPoint(position: NormalizedPoint(x: 0.8, y: 0.7))
                    ]
                )
            ])),
            blendMode: .screen
        )

        let comp = MultiLayerComposition(name: "Overlay Comp", duration: MediaTime(seconds: 2.0), layers: [textLayer, paintLayer])
        let canvas = CanvasSettings(aspectRatio: .square1x1, resolution: PixelSize(width: 256, height: 256), frameRate: .fps60, backgroundFill: .solidColor(.black))
        let output = try makeSharedBGRA(device: context.device, width: 256, height: 256)

        let cmd = try XCTUnwrap(context.commandQueue.makeCommandBuffer())
        try compositor.render(
            composition: comp,
            canvas: canvas,
            at: MediaTime(seconds: 0.5),
            sources: LayerTextureSource(),
            targetTexture: output,
            commandBuffer: cmd
        )
        cmd.commit()
        cmd.waitUntilCompleted()

        // Verify bright non-black pixels rendered onto the black background
        var bytes = [UInt8](repeating: 0, count: 256 * 256 * 4)
        output.getBytes(&bytes, bytesPerRow: 256 * 4, from: MTLRegionMake2D(0, 0, 256, 256), mipmapLevel: 0)
        var brightPixels = 0
        for i in stride(from: 0, to: bytes.count, by: 4) {
            if Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2]) > 90 {
                brightPixels += 1
            }
        }
        XCTAssertGreaterThan(brightPixels, 500, "Compositor should composite both .text3D and .neonPaint layers")
    }
}
