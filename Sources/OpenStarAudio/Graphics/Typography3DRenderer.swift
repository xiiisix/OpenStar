import CoreGraphics
import CoreText
import Foundation
import Metal
import OpenStarCore
import OpenStarMetal

/// Evaluated per-character transform & visibility state produced by `TextCharacterAnimator`s.
public struct EvaluatedGlyphMotion: Sendable, Equatable {
    public var offsetX: Double
    public var offsetY: Double
    public var scale: Double
    public var rotationRadians: Double
    public var opacity: Double
    public var blurRadius: Double

    public static let identity = EvaluatedGlyphMotion(
        offsetX: 0.0,
        offsetY: 0.0,
        scale: 1.0,
        rotationRadians: 0.0,
        opacity: 1.0,
        blurRadius: 0.0
    )
}

/// CoreText + CoreGraphics + Metal 3D Typography renderer supporting custom `.ttf`/`.otf` fonts,
/// linear/radial/angular gradient fills, multi-layer outlines, drop shadows, 3D extrusion depth,
/// curved arc baselines, and all 6 per-character staggered animators.
public final class Typography3DRenderer: @unchecked Sendable {
    public let device: any MTLDevice
    public let evaluator: PropertyEvaluator
    public let fontResolver: (@Sendable (AssetID) -> URL?)?

    public init(
        device: any MTLDevice,
        evaluator: PropertyEvaluator = PropertyEvaluator(),
        fontResolver: (@Sendable (AssetID) -> URL?)? = nil
    ) {
        self.device = device
        self.evaluator = evaluator
        self.fontResolver = fontResolver
    }

    /// Evaluates stacked `TextCharacterAnimator`s for character index `charIndex` of `totalChars` at `time`.
    public func evaluateCharacterMotion(
        animators: [TextCharacterAnimator],
        charIndex: Int,
        totalChars: Int,
        time: MediaTime
    ) -> EvaluatedGlyphMotion {
        var motion = EvaluatedGlyphMotion.identity
        let tSec = time.seconds

        for anim in animators where anim.isEnabled {
            let rawProgress = min(max(evaluator.evaluate(anim.progress, at: time), 0.0), 1.0)
            let staggerStart = Double(charIndex) * anim.staggerDelaySeconds
            let localT = max(0.0, tSec - staggerStart)
            let phase = localT * anim.frequency * 2.0 * Double.pi
            let easedProg = evaluator.easingEvaluator.evaluate(easing: anim.easing, t: rawProgress)

            switch anim.kind {
            case .typewriter:
                let threshold = totalChars > 0 ? Double(charIndex + 1) / Double(totalChars) : 1.0
                if rawProgress < threshold - 1e-4 {
                    motion.opacity = 0.0
                }
            case .wave:
                motion.offsetY += sin(phase) * anim.amplitude * 18.0 * easedProg
            case .bounce:
                motion.offsetY -= abs(sin(phase)) * anim.amplitude * 24.0 * easedProg
            case .scale:
                let delta = (0.5 + 0.5 * sin(phase)) * 0.35 * anim.amplitude * easedProg
                motion.scale *= max(0.05, 1.0 + delta)
            case .rotation:
                motion.rotationRadians += sin(phase) * 0.32 * anim.amplitude * easedProg
            case .blur:
                motion.blurRadius += (1.0 - easedProg) * abs(anim.amplitude) * 12.0
            }
        }
        return motion
    }

    /// Rasterizes `TypographySpec` at `time` and uploads into `targetTexture` via GPU staging blit.
    public func render(
        spec: TypographySpec,
        time: MediaTime,
        frameRate: FrameRate = .fps60,
        into targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let width = Swift.max(1, targetTexture.width)
        let height = Swift.max(1, targetTexture.height)
        let bytesPerRow = width * 4
        var pixelBuffer = [UInt8](repeating: 0, count: bytesPerRow * height)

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
            ctx.setAllowsFontSmoothing(true)

            drawTypography(spec: spec, time: time, in: ctx, width: CGFloat(width), height: CGFloat(height))
        }

        try Self.uploadBGRA8Pixels(
            pixelBuffer,
            width: width,
            height: height,
            device: device,
            targetTexture: targetTexture,
            commandBuffer: commandBuffer
        )
    }

    private func drawTypography(
        spec: TypographySpec,
        time: MediaTime,
        in ctx: CGContext,
        width: CGFloat,
        height: CGFloat
    ) {
        let lines = spec.text.components(separatedBy: .newlines)
        guard !lines.isEmpty else { return }

        let baseFontSize = CGFloat(Swift.max(6.0, evaluator.evaluate(spec.fontSize, at: time)))
        // Scale typography proportionally to canvas short edge (1080px reference)
        let scaleFactor = Swift.min(width, height) / 1080.0
        let fontSize = Swift.max(8.0, baseFontSize * scaleFactor)
        let kerning = CGFloat(evaluator.evaluate(spec.letterKerning, at: time)) * scaleFactor
        let arcCurvature = min(max(evaluator.evaluate(spec.arcCurvature, at: time), -1.0), 1.0)
        let font = resolveFont(spec: spec, size: fontSize)

        let lineHeight = fontSize * CGFloat(spec.lineHeightMultiplier)
        let totalTextHeight = lineHeight * CGFloat(lines.count)
        let topBaselineY = height * 0.5 + totalTextHeight * 0.5 - lineHeight * 0.72
        let totalChars = Swift.max(1, spec.text.count)

        var globalCharIndex = 0

        for (lineIdx, lineText) in lines.enumerated() {
            let chars = Array(lineText)
            if chars.isEmpty { continue }

            let advances = chars.map { ch -> CGFloat in
                let attrStr = CFAttributedStringCreate(
                    nil,
                    String(ch) as CFString,
                    [kCTFontAttributeName: font] as CFDictionary
                )!
                let ctLine = CTLineCreateWithAttributedString(attrStr)
                return CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil)) + kerning
            }
            let totalLineWidth = advances.reduce(0, +)
            let startX: CGFloat
            switch spec.alignment {
            case .leading:
                startX = width * 0.08
            case .center:
                startX = (width - totalLineWidth) * 0.5
            case .trailing:
                startX = width * 0.92 - totalLineWidth
            }

            let baselineY = topBaselineY - CGFloat(lineIdx) * lineHeight
            var cursorX = startX

            for (idx, ch) in chars.enumerated() {
                let adv = advances[idx]
                let charCenterX = cursorX + adv * 0.5
                cursorX += adv

                let motion = evaluateCharacterMotion(
                    animators: spec.perCharacterAnimators,
                    charIndex: globalCharIndex,
                    totalChars: totalChars,
                    time: time
                )
                globalCharIndex += 1

                guard motion.opacity > 0.005 else { continue }

                // Circular arc baseline offset & tangential rotation
                let normFromCenter = totalLineWidth > 1.0
                    ? Double((charCenterX - (startX + totalLineWidth * 0.5)) / (totalLineWidth * 0.5))
                    : 0.0
                let arcLiftY = CGFloat(arcCurvature * Double(fontSize) * 0.95 * (1.0 - normFromCenter * normFromCenter))
                let arcAngle = CGFloat(-arcCurvature * normFromCenter * 0.42)

                let drawX = charCenterX + CGFloat(motion.offsetX) * scaleFactor
                let drawY = baselineY - CGFloat(motion.offsetY) * scaleFactor + arcLiftY

                ctx.saveGState()
                ctx.setAlpha(CGFloat(min(max(motion.opacity, 0.0), 1.0)))
                ctx.translateBy(x: drawX, y: drawY)
                ctx.rotate(by: CGFloat(motion.rotationRadians) + arcAngle)
                ctx.scaleBy(x: CGFloat(motion.scale), y: CGFloat(motion.scale))

                drawStyledGlyph(
                    String(ch),
                    font: font,
                    advance: adv,
                    fontSize: fontSize,
                    scaleFactor: scaleFactor,
                    spec: spec,
                    extraBlur: CGFloat(motion.blurRadius) * scaleFactor,
                    in: ctx
                )
                ctx.restoreGState()
            }
        }
    }

    private func drawStyledGlyph(
        _ charStr: String,
        font: CTFont,
        advance: CGFloat,
        fontSize: CGFloat,
        scaleFactor: CGFloat,
        spec: TypographySpec,
        extraBlur: CGFloat,
        in ctx: CGContext
    ) {
        let originX = -advance * 0.5
        let originY = -fontSize * 0.3

        // 1. Optional drop shadow
        if let shadow = spec.dropShadow {
            let shadowOffset = CGSize(
                width: CGFloat(shadow.offset.x) * fontSize * 4.0,
                height: -CGFloat(shadow.offset.y) * fontSize * 4.0
            )
            ctx.saveGState()
            ctx.setShadow(
                offset: shadowOffset,
                blur: CGFloat(shadow.blurRadius) * scaleFactor + extraBlur,
                color: cgColor(shadow.color)
            )
            drawCTLine(charStr, font: font, fillColor: shadow.color, stroke: nil, at: CGPoint(x: originX, y: originY), in: ctx)
            ctx.restoreGState()
        }

        // 2. Multi-slice 3D Extrusion depth
        let extrusionSteps = Int((spec.extrusionDepth3D * Double(scaleFactor)).rounded())
        if extrusionSteps > 0 {
            let clampedSteps = Swift.min(32, extrusionSteps)
            for step in stride(from: clampedSteps, through: 1, by: -1) {
                let t = Double(step) / Double(clampedSteps)
                let shade = 0.14 + (1.0 - t) * 0.22
                let extrudeColor = ColorRGBA(r: shade * 0.7, g: shade * 0.8, b: shade, a: 0.92)
                let dx = CGFloat(step) * 0.85
                let dy = -CGFloat(step) * 1.05
                drawCTLine(
                    charStr,
                    font: font,
                    fillColor: extrudeColor,
                    stroke: nil,
                    at: CGPoint(x: originX + dx, y: originY + dy),
                    in: ctx
                )
            }
        }

        // 3. Multi-layer outlines (outermost first)
        for outline in spec.outlines.reversed() {
            let strokeW = CGFloat(outline.width) * scaleFactor
            guard strokeW > 0.1 else { continue }
            ctx.saveGState()
            if outline.blurRadius > 0.0 || extraBlur > 0.0 {
                ctx.setShadow(
                    offset: .zero,
                    blur: CGFloat(outline.blurRadius) * scaleFactor + extraBlur,
                    color: cgColor(outline.color)
                )
            }
            drawCTLine(
                charStr,
                font: font,
                fillColor: nil,
                stroke: (outline.color, strokeW),
                at: CGPoint(x: originX, y: originY),
                in: ctx
            )
            ctx.restoreGState()
        }

        // 4. Primary Fill (Solid or Multi-Stop Gradient)
        switch spec.fill {
        case .solid(let color):
            drawCTLine(charStr, font: font, fillColor: color, stroke: nil, at: CGPoint(x: originX, y: originY), in: ctx)
        case .gradient(let gradSpec):
            drawGradientGlyph(charStr, font: font, gradient: gradSpec, origin: CGPoint(x: originX, y: originY), boundsSize: CGSize(width: advance, height: fontSize), in: ctx)
        }
    }

    private func drawCTLine(
        _ text: String,
        font: CTFont,
        fillColor: ColorRGBA?,
        stroke: (ColorRGBA, CGFloat)?,
        at origin: CGPoint,
        in ctx: CGContext
    ) {
        var attrs: [CFString: Any] = [kCTFontAttributeName: font]
        if let fill = fillColor {
            attrs[kCTForegroundColorAttributeName] = cgColor(fill)
        }
        if let (strokeColor, width) = stroke {
            attrs[kCTStrokeColorAttributeName] = cgColor(strokeColor)
            attrs[kCTStrokeWidthAttributeName] = NSNumber(value: Double(width))
        }
        let attrStr = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        ctx.textMatrix = .identity
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
    }

    private func drawGradientGlyph(
        _ text: String,
        font: CTFont,
        gradient: GradientSpec,
        origin: CGPoint,
        boundsSize: CGSize,
        in ctx: CGContext
    ) {
        // Clip using glyph text drawing mode, then paint CoreGraphics gradient
        let attrStr = CFAttributedStringCreate(
            nil,
            text as CFString,
            [kCTFontAttributeName: font, kCTForegroundColorAttributeName: cgColor(.white)] as CFDictionary
        )!
        let line = CTLineCreateWithAttributedString(attrStr)

        ctx.saveGState()
        ctx.setTextDrawingMode(.clip)
        ctx.textMatrix = .identity
        ctx.textPosition = origin
        CTLineDraw(line, ctx)

        let stops = gradient.stops.isEmpty
            ? [GradientStop(position: 0, color: .neonViolet), GradientStop(position: 1, color: .neonCyan)]
            : gradient.stops
        let colors = stops.map { cgColor($0.color) } as CFArray
        let locations = stops.map { CGFloat($0.position) }
        if let cgGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
            let rad = gradient.angleDegrees * Double.pi / 180.0
            let halfW = Swift.max(1.0, boundsSize.width * 0.6)
            let halfH = Swift.max(1.0, boundsSize.height * 0.6)
            let dx = CGFloat(cos(rad)) * halfW
            let dy = CGFloat(sin(rad)) * halfH
            switch gradient.kind {
            case .linear, .angular:
                ctx.drawLinearGradient(
                    cgGrad,
                    start: CGPoint(x: -dx, y: -dy),
                    end: CGPoint(x: dx, y: dy),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            case .radial:
                ctx.drawRadialGradient(
                    cgGrad,
                    startCenter: .zero,
                    startRadius: 0,
                    endCenter: .zero,
                    endRadius: Swift.max(halfW, halfH),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
        }
        ctx.restoreGState()
    }

    private func resolveFont(spec: TypographySpec, size: CGFloat) -> CTFont {
        if let customAssetID = spec.customFontAssetID,
           let url = fontResolver?(customAssetID),
           let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
           let first = descriptors.first {
            return CTFontCreateWithFontDescriptor(first, size, nil)
        }
        return CTFontCreateWithName(spec.fontName as CFString, size, nil)
    }

    private func cgColor(_ c: ColorRGBA) -> CGColor {
        CGColor(
            colorSpace: CGColorSpaceCreateDeviceRGB(),
            components: [CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), CGFloat(c.a)]
        )!
    }

    internal static func uploadBGRA8Pixels(
        _ pixels: [UInt8],
        width: Int,
        height: Int,
        device: any MTLDevice,
        targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: targetTexture.pixelFormat,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let staging = device.makeTexture(descriptor: desc) else {
            throw OpenStarAudioError.stagingTextureCreationFailed(width: width, height: height)
        }

        let bytesPerRow = width * 4
        pixels.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            staging.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: bytesPerRow
            )
        }

        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw OpenStarAudioError.blitEncoderCreationFailed
        }
        blit.copy(
            from: staging,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: width, height: height, depth: 1),
            to: targetTexture,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()

        let box = OverlayStagingTextureBox(texture: staging)
        commandBuffer.addCompletedHandler { _ in
            _ = box
        }
    }
}
