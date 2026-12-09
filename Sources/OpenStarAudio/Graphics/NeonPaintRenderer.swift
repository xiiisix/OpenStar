import CoreGraphics
import Foundation
import Metal
import OpenStarCore
import OpenStarMetal

/// Pressure-sensitive Neon Scribble & Frame-by-Frame Paint renderer supporting all 4
/// `PaintBrushStyle`s (`.solid`, `.dashed`, `.calligraphic`, `.glowingNeon`), quadratic spline
/// smoothing, eraser cutout strokes, and zero-stall Metal staging blit upload.
public final class NeonPaintRenderer: @unchecked Sendable {
    public let device: any MTLDevice

    public init(device: any MTLDevice) {
        self.device = device
    }

    /// Returns the subset of strokes visible at `time` for a given `frameRate`.
    public static func visibleStrokes(
        in spec: NeonPaintSpec,
        at time: MediaTime,
        frameRate: FrameRate
    ) -> [PaintStroke] {
        let currentFrame = time.frameIndex(at: frameRate)
        return spec.strokes.filter { stroke in
            guard !stroke.points.isEmpty else { return false }
            if let boundFrame = stroke.frameIndex {
                return boundFrame == currentFrame
            }
            return true
        }
    }

    /// Rasterizes visible paint strokes in `spec` at `time` and uploads into `targetTexture`.
    public func render(
        spec: NeonPaintSpec,
        time: MediaTime,
        frameRate: FrameRate = .fps60,
        into targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let width = Swift.max(1, targetTexture.width)
        let height = Swift.max(1, targetTexture.height)
        let bytesPerRow = width * 4
        var pixelBuffer = [UInt8](repeating: 0, count: bytesPerRow * height)

        let strokes = Self.visibleStrokes(in: spec, at: time, frameRate: frameRate)
        if !strokes.isEmpty {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

            try pixelBuffer.withUnsafeMutableBytes { rawBuf in
                guard let basePtr = rawBuf.baseAddress,
                      let ctx = CGContext(
                          data: basePtr,
                          width: width,
                          height: height,
                          bitsPerComponent: 8,
                          bytesPerRow: bytesPerRow,
                          space: colorSpace,
                          bitmapInfo: bitmapInfo
                      ) else {
                    throw OpenStarAudioError.graphicsContextCreationFailed(width: width, height: height)
                }

                ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldAntialias(true)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)

                // Normalized points use top-left (0,0) -> bottom-right (1,1)
                ctx.translateBy(x: 0, y: CGFloat(height))
                ctx.scaleBy(x: 1, y: -1)

                let w = CGFloat(width)
                let h = CGFloat(height)
                let minDim = Swift.min(w, h)

                for stroke in strokes {
                    drawStroke(stroke, width: w, height: h, minDim: minDim, in: ctx)
                }
            }
        }

        try Typography3DRenderer.uploadBGRA8Pixels(
            pixelBuffer,
            width: width,
            height: height,
            device: device,
            targetTexture: targetTexture,
            commandBuffer: commandBuffer
        )
    }

    private func drawStroke(
        _ stroke: PaintStroke,
        width: CGFloat,
        height: CGFloat,
        minDim: CGFloat,
        in ctx: CGContext
    ) {
        let cgPoints = stroke.points.map {
            CGPoint(x: CGFloat($0.position.x) * width, y: CGFloat($0.position.y) * height)
        }
        let baseWidth = Swift.max(1.0, CGFloat(stroke.lineWidth) * minDim)

        ctx.saveGState()
        if stroke.isEraser {
            ctx.setBlendMode(.clear)
            ctx.setStrokeColor(cgColor(.black))
            ctx.setLineWidth(baseWidth * 1.35)
            addSmoothPath(cgPoints, to: ctx)
            ctx.strokePath()
            ctx.restoreGState()
            return
        }

        switch stroke.brushStyle {
        case .solid:
            ctx.setStrokeColor(cgColor(stroke.color))
            ctx.setLineWidth(baseWidth)
            addSmoothPath(cgPoints, to: ctx)
            ctx.strokePath()

        case .dashed:
            ctx.setStrokeColor(cgColor(stroke.color))
            ctx.setLineWidth(baseWidth)
            let dash = Swift.max(2.0, CGFloat(stroke.dashLength) * minDim)
            let gap = Swift.max(2.0, CGFloat(stroke.dashGap) * minDim)
            ctx.setLineDash(phase: 0, lengths: [dash, gap])
            addSmoothPath(cgPoints, to: ctx)
            ctx.strokePath()

        case .calligraphic:
            ctx.setStrokeColor(cgColor(stroke.color))
            if cgPoints.count == 1 {
                let r = baseWidth * CGFloat(stroke.points[0].pressure) * 0.5
                ctx.setFillColor(cgColor(stroke.color))
                ctx.fillEllipse(in: CGRect(x: cgPoints[0].x - r, y: cgPoints[0].y - r, width: r * 2, height: r * 2))
            } else {
                for i in 1..<cgPoints.count {
                    let p0 = stroke.points[i - 1].pressure
                    let p1 = stroke.points[i].pressure
                    let avgPressure = CGFloat((p0 + p1) * 0.5)
                    let segWidth = Swift.max(1.0, baseWidth * (0.35 + 1.15 * avgPressure))
                    ctx.setLineWidth(segWidth)
                    ctx.beginPath()
                    ctx.move(to: cgPoints[i - 1])
                    ctx.addLine(to: cgPoints[i])
                    ctx.strokePath()
                }
            }

        case .glowingNeon:
            let outerColor = stroke.glowColor ?? stroke.color
            let glowBlur = Swift.max(2.0, CGFloat(stroke.glowRadius) * minDim)

            // Pass 1: Wide outer neon aura with Gaussian shadow glow
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: glowBlur, color: cgColor(outerColor))
            ctx.setStrokeColor(cgColor(outerColor))
            ctx.setLineWidth(baseWidth * 1.45)
            addSmoothPath(cgPoints, to: ctx)
            ctx.strokePath()
            ctx.restoreGState()

            // Pass 2: Medium colored bloom tube
            ctx.setStrokeColor(cgColor(ColorRGBA(r: outerColor.r, g: outerColor.g, b: outerColor.b, a: 0.85)))
            ctx.setLineWidth(baseWidth)
            addSmoothPath(cgPoints, to: ctx)
            ctx.strokePath()

            // Pass 3: White-hot inner neon filament core
            ctx.setStrokeColor(cgColor(stroke.color))
            ctx.setLineWidth(Swift.max(1.0, baseWidth * 0.45))
            addSmoothPath(cgPoints, to: ctx)
            ctx.strokePath()
        }

        ctx.restoreGState()
    }

    private func addSmoothPath(_ points: [CGPoint], to ctx: CGContext) {
        guard let first = points.first else { return }
        ctx.beginPath()
        if points.count == 1 {
            ctx.move(to: first)
            ctx.addLine(to: CGPoint(x: first.x + 0.5, y: first.y))
            return
        }
        ctx.move(to: first)
        if points.count == 2 {
            ctx.addLine(to: points[1])
            return
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(
                x: (points[i].x + points[i + 1].x) * 0.5,
                y: (points[i].y + points[i + 1].y) * 0.5
            )
            ctx.addQuadCurve(to: mid, control: points[i])
        }
        if let last = points.last {
            ctx.addLine(to: last)
        }
    }

    private func cgColor(_ c: ColorRGBA) -> CGColor {
        CGColor(
            colorSpace: CGColorSpaceCreateDeviceRGB(),
            components: [CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a)]
        )!
    }
}
