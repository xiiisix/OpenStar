import Foundation
import CoreImage
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import UIKit
import OpenStarCore

public struct QRCardTheme: Sendable, Hashable {
    public static let openStarDark = QRCardTheme()

    public var cardWidth: Int
    public var cardHeight: Int
    public var backgroundTopColor: ColorRGBA
    public var backgroundBottomColor: ColorRGBA
    public var accentStartColor: ColorRGBA
    public var accentEndColor: ColorRGBA

    public init(
        cardWidth: Int = 1080,
        cardHeight: Int = 1440,
        backgroundTopColor: ColorRGBA = ColorRGBA(r: 0.06, g: 0.07, b: 0.14, a: 1.0),
        backgroundBottomColor: ColorRGBA = ColorRGBA(r: 0.02, g: 0.02, b: 0.05, a: 1.0),
        accentStartColor: ColorRGBA = .neonViolet,
        accentEndColor: ColorRGBA = .neonCyan
    ) {
        self.cardWidth = max(540, cardWidth)
        self.cardHeight = max(720, cardHeight)
        self.backgroundTopColor = backgroundTopColor
        self.backgroundBottomColor = backgroundBottomColor
        self.accentStartColor = accentStartColor
        self.accentEndColor = accentEndColor
    }
}

public struct RenderedQRCard: @unchecked Sendable {
    public var image: CGImage
    public var pngData: Data
    public var encodeResult: QREncodeResult

    public var uiImage: UIImage {
        UIImage(cgImage: image)
    }

    public init(image: CGImage, pngData: Data, encodeResult: QREncodeResult) {
        self.image = image
        self.pngData = pngData
        self.encodeResult = encodeResult
    }
}

/// Renders crisp nearest-neighbor QR matrices and shareable high-DPI OpenStar Preset Cards
/// using `CoreImage`, `CoreGraphics`, `CoreText`, and `ImageIO`.
public enum QRCardRenderer {
    public static func generateQRMatrixImage(
        from qrString: String,
        correctionLevel: QRErrorCorrectionLevel = .medium,
        targetDimension: Int = 720
    ) throws -> CGImage {
        guard let messageData = qrString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            throw OpenStarQRError.qrGenerationFailed
        }
        filter.setValue(messageData, forKey: "inputMessage")
        filter.setValue(correctionLevel.rawValue, forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else {
            throw OpenStarQRError.qrGenerationFailed
        }

        let extent = outputImage.extent
        guard extent.width > 0, extent.height > 0 else {
            throw OpenStarQRError.qrGenerationFailed
        }

        let scale = max(1, Int(floor(Double(targetDimension) / extent.width)))
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            throw OpenStarQRError.qrGenerationFailed
        }
        return cgImage
    }

    public static func renderPresetCard(
        for preset: OpenStarQRPreset,
        theme: QRCardTheme = .openStarDark
    ) throws -> RenderedQRCard {
        let encoded = try QRCodeCodec.encode(preset)
        let qrDimension = Int(Double(theme.cardWidth) * 0.68)
        let qrCGImage = try generateQRMatrixImage(
            from: encoded.qrString,
            correctionLevel: encoded.recommendedECC,
            targetDimension: qrDimension
        )

        let width = theme.cardWidth
        let height = theme.cardHeight
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw OpenStarQRError.qrGenerationFailed
        }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)

        // 1. Dark atmospheric gradient backdrop
        if let bgGradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [cgColor(theme.backgroundBottomColor), cgColor(theme.backgroundTopColor)] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                bgGradient,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: CGFloat(width), y: CGFloat(height)),
                options: []
            )
        }

        // 2. Outer glass card frame
        let cardInset: CGFloat = CGFloat(width) * 0.055
        let cardRect = bounds.insetBy(dx: cardInset, dy: cardInset)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 44, cornerHeight: 44, transform: nil)
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.setFillColor(CGColor(red: 0.09, green: 0.11, blue: 0.19, alpha: 0.92))
        ctx.fillPath()
        ctx.addPath(cardPath)
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14))
        ctx.setLineWidth(3.0)
        ctx.strokePath()
        ctx.restoreGState()

        // 3. Kind badge pill near top of card
        let pillWidth: CGFloat = 340
        let pillHeight: CGFloat = 52
        let pillRect = CGRect(
            x: cardRect.midX - pillWidth * 0.5,
            y: cardRect.maxY - 120,
            width: pillWidth,
            height: pillHeight
        )
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.clip()
        if let pillGrad = CGGradient(
            colorsSpace: colorSpace,
            colors: [cgColor(theme.accentStartColor), cgColor(theme.accentEndColor)] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(
                pillGrad,
                start: CGPoint(x: pillRect.minX, y: pillRect.midY),
                end: CGPoint(x: pillRect.maxX, y: pillRect.midY),
                options: []
            )
        }
        ctx.restoreGState()

        drawCenteredText(
            preset.kind.displayBadge,
            in: ctx,
            centerX: cardRect.midX,
            baselineY: pillRect.midY - 9,
            fontSize: 24,
            bold: true,
            color: CGColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
        )

        // 4. Preset title & creator line
        drawCenteredText(
            preset.name,
            in: ctx,
            centerX: cardRect.midX,
            baselineY: pillRect.minY - 64,
            fontSize: 44,
            bold: true,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        )

        drawCenteredText(
            "by \(preset.author)",
            in: ctx,
            centerX: cardRect.midX,
            baselineY: pillRect.minY - 108,
            fontSize: 24,
            bold: false,
            color: CGColor(red: 0.72, green: 0.78, blue: 0.90, alpha: 1)
        )

        // 5. Crisp white quiet-zone container holding the QR matrix
        let containerSize = CGFloat(qrDimension) + 96.0
        let qrContainerRect = CGRect(
            x: cardRect.midX - containerSize * 0.5,
            y: cardRect.midY - containerSize * 0.5 - 10,
            width: containerSize,
            height: containerSize
        )
        let qrContainerPath = CGPath(roundedRect: qrContainerRect, cornerWidth: 32, cornerHeight: 32, transform: nil)
        ctx.addPath(qrContainerPath)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()

        let qrDrawRect = qrContainerRect.insetBy(dx: 48.0, dy: 48.0)
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.draw(qrCGImage, in: qrDrawRect)
        ctx.restoreGState()

        // 6. Summary stats & OpenStar footer
        let statsText = "\(preset.metadata.layerCount) Layers  •  \(preset.metadata.effectCount) Effects  •  \(preset.metadata.keyframeCount) Keyframes"
        drawCenteredText(
            statsText,
            in: ctx,
            centerX: cardRect.midX,
            baselineY: qrContainerRect.minY - 68,
            fontSize: 24,
            bold: true,
            color: cgColor(theme.accentEndColor)
        )

        drawCenteredText(
            "OPENSTAR  •  SCAN TO IMPORT PRESET",
            in: ctx,
            centerX: cardRect.midX,
            baselineY: cardRect.minY + 56,
            fontSize: 20,
            bold: true,
            color: CGColor(red: 0.65, green: 0.70, blue: 0.82, alpha: 0.9)
        )

        guard let cardCGImage = ctx.makeImage() else {
            throw OpenStarQRError.qrGenerationFailed
        }

        let pngMutableData = CFDataCreateMutable(kCFAllocatorDefault, 0)
        guard let pngDataRef = pngMutableData,
              let destination = CGImageDestinationCreateWithData(
                pngDataRef,
                UTType.png.identifier as CFString,
                1,
                nil
              ) else {
            throw OpenStarQRError.qrGenerationFailed
        }
        CGImageDestinationAddImage(destination, cardCGImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw OpenStarQRError.qrGenerationFailed
        }

        return RenderedQRCard(
            image: cardCGImage,
            pngData: pngDataRef as Data,
            encodeResult: encoded
        )
    }

    private static func cgColor(_ c: ColorRGBA) -> CGColor {
        CGColor(red: c.r, green: c.g, blue: c.b, alpha: c.a)
    }

    private static func drawCenteredText(
        _ text: String,
        in context: CGContext,
        centerX: CGFloat,
        baselineY: CGFloat,
        fontSize: CGFloat,
        bold: Bool,
        color: CGColor
    ) {
        let fontName = (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString
        let font = CTFontCreateWithName(fontName, fontSize, nil)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        guard let attrString = CFAttributedStringCreate(
            kCFAllocatorDefault,
            text as CFString,
            attributes as CFDictionary
        ) else {
            return
        }
        let line = CTLineCreateWithAttributedString(attrString)
        let lineBounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)

        context.saveGState()
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: centerX - lineBounds.width * 0.5, y: baselineY)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
