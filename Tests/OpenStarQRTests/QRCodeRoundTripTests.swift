import XCTest
@testable import OpenStarQR
@testable import OpenStarCore

final class QRCodeRoundTripTests: XCTestCase {
    func testEffectChainAndCustomGraphQRRoundTripWithCardScan() throws {
        var shake = EffectCatalog.makeInstance(of: .cameraShake)
        shake.parameters["amplitude"]?.upsertKeyframe(
            Keyframe(time: .zero, value: .float(0.65), easingOut: .cubicBezier(.easeOut))
        )
        let rgb = EffectCatalog.makeInstance(of: .rgbSplitChromatic)

        let effectPreset = OpenStarQRPreset.effectChain(
            name: "Beat Shake Split",
            author: "OpenStar",
            effects: [shake, rgb]
        )

        let encoded = try QRCodeCodec.encode(effectPreset)
        XCTAssertTrue(encoded.qrString.hasPrefix(OpenStarQRConstants.prefix))
        XCTAssertLessThan(encoded.compressionRatio, 1.0)
        XCTAssertFalse(encoded.exceedsRecommendedDensity)

        let decodedStringPreset = try QRCodeCodec.decode(encoded.qrString)
        XCTAssertEqual(decodedStringPreset, effectPreset)

        // Render high-DPI PNG card and scan back with CIDetector
        let card = try QRCardRenderer.renderPresetCard(for: effectPreset)
        let pngHeader = Array(card.pngData.prefix(8))
        XCTAssertEqual(pngHeader, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        let scannedFromCG = try QRImageScanner.scan(cgImage: card.image)
        XCTAssertEqual(scannedFromCG, [effectPreset])

        let scannedFromPNG = try QRImageScanner.scan(imageData: card.pngData)
        XCTAssertEqual(scannedFromPNG, [effectPreset])

        // Custom Bezier Graph QR round-trip
        let customGraph = GraphPreset(
            name: "Hyper Whip",
            category: .userCustom,
            easing: .cubicBezier(CubicBezierCurve(x1: 0.12, y1: 1.42, x2: 0.22, y2: 1.0))
        )
        let graphPreset = OpenStarQRPreset.customGraph(author: "Alex", preset: customGraph)
        let graphCard = try QRCardRenderer.renderPresetCard(for: graphPreset)
        let scannedGraph = try QRImageScanner.scan(cgImage: graphCard.image)
        XCTAssertEqual(scannedGraph, [graphPreset])
    }

    func testMultiLayerPresetQRRoundTrip() throws {
        let parentID = LayerID()
        let comp = MultiLayerComposition(
            name: "2-Layer Whip Comp",
            duration: MediaTime(seconds: 3.0),
            layers: [
                Layer(
                    id: parentID,
                    name: "Null Parent",
                    zIndex: 0,
                    kind: .nullController,
                    transform: Transform3D(
                        rotationZ: AnimatableProperty(
                            baseValue: 0.0,
                            keyframes: [
                                Keyframe(time: .zero, value: -90.0, easingOut: .cubicBezier(.easeOut)),
                                Keyframe(time: MediaTime(seconds: 0.5), value: 0.0)
                            ]
                        )
                    )
                ),
                Layer(
                    name: "Foreground",
                    zIndex: 1,
                    kind: .liveCamera,
                    parentLayerID: parentID,
                    blendMode: .screen,
                    effects: [EffectCatalog.makeInstance(of: .motionTile)]
                )
            ]
        )
        let preset = OpenStarQRPreset.multiLayer(name: "Whip Rig", author: "OpenStar", composition: comp)
        let card = try QRCardRenderer.renderPresetCard(for: preset)
        XCTAssertLessThanOrEqual(card.encodeResult.qrString.utf8.count, OpenStarQRConstants.hardSingleQRMaxChars)

        let scanned = try QRImageScanner.scan(cgImage: card.image)
        XCTAssertEqual(scanned, [preset])
    }

    func testVelocityAndTextStylePresetRoundTrips() throws {
        let velocityPreset = OpenStarQRPreset.velocityCurve(
            name: "Beat Ramp",
            curve: VelocityCurve(
                interpolation: .opticalFlow,
                points: [
                    VelocityControlPoint(time: .zero, speedMultiplier: 0.3),
                    VelocityControlPoint(time: MediaTime(seconds: 0.4), speedMultiplier: 6.0)
                ]
            )
        )
        let decodedVelocity = try QRCodeCodec.decode(try QRCodeCodec.encode(velocityPreset).qrString)
        XCTAssertEqual(decodedVelocity, velocityPreset)

        let textPreset = OpenStarQRPreset.textStyle(
            name: "Neon Arc",
            typography: TypographySpec(
                text: "OPENSTAR",
                fill: .gradient(GradientSpec()),
                outlines: [TextOutlineLayer(color: .neonCyan, width: 4.0)],
                extrusionDepth3D: 8.0,
                arcCurvature: AnimatableProperty(baseValue: 0.35),
                perCharacterAnimators: [TextCharacterAnimator(kind: .typewriter)]
            )
        )
        let decodedText = try QRCodeCodec.decode(try QRCodeCodec.encode(textPreset).qrString)
        XCTAssertEqual(decodedText, textPreset)
    }

    func testInvalidPrefixAndCapacityGuard() {
        XCTAssertThrowsError(try QRCodeCodec.decode("https://example.com/not-openstar")) { error in
            XCTAssertEqual(error as? OpenStarQRError, .invalidPrefix)
        }

        // Construct an enormous composition exceeding single-QR capacity
        var hugeLayers: [Layer] = []
        for idx in 0..<25 {
            var bigFX = EffectCatalog.makeInstance(of: .colorGradingSuite)
            for k in 0..<40 {
                bigFX.parameters["exposure"]?.upsertKeyframe(
                    Keyframe(time: MediaTime(seconds: Double(k) * 0.1), value: .float(Double(k % 3) - 1.0))
                )
            }
            hugeLayers.append(Layer(name: "Layer \(idx) \(UUID().uuidString)", zIndex: idx, kind: .adjustment, effects: [bigFX]))
        }
        let oversized = OpenStarQRPreset.multiLayer(
            name: "Too Big",
            composition: MultiLayerComposition(layers: hugeLayers)
        )
        XCTAssertThrowsError(try QRCodeCodec.encode(oversized)) { error in
            guard case .payloadExceedsQRCapacity = error as? OpenStarQRError else {
                return XCTFail("Expected payloadExceedsQRCapacity, got \(error)")
            }
        }
    }
}
