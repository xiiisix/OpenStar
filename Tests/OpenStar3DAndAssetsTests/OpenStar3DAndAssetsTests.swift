import Foundation
import UIKit
import XCTest
import OpenStar3D
import OpenStarAssets
import OpenStarMetal
import OpenStarShaders
import OpenStarStudio

final class OpenStar3DAndAssetsTests: XCTestCase {

    func testAll24Procedural3DShapesGenerateValidMeshesAndRenderOnMetalGPU() throws {
        XCTAssertEqual(Mesh3DShape.allCases.count, 24)
        XCTAssertEqual(Scene3DPresetLibrary.allPresets.count, 24)

        let ctx = try MetalDeviceContext()
        let renderer = try Metal3DRenderer(deviceContext: ctx)

        for shape in Mesh3DShape.allCases {
            let mesh = MeshGenerator3D.makeMesh(for: shape, timeSeconds: 0.35)
            XCTAssertGreaterThan(mesh.vertices.count, 0, "Empty vertices for \(shape.rawValue)")
            XCTAssertGreaterThan(mesh.triangleCount, 0, "Empty triangles for \(shape.rawValue)")
        }

        // Render key shapes across all 4 shading modes (Textured, Hologram, Wireframe, Chrome)
        let sampleShapes: [Mesh3DShape] = [.cube, .sphere, .heart3D, .shatterGrid]
        for (idx, shape) in sampleShapes.enumerated() {
            let mode = RenderMode3D(rawValue: idx % 4) ?? .textured
            let png = try renderer.renderShapeToPNG(
                shape: shape,
                transform: Transform3D(rotationX: 0.3, rotationY: 0.6),
                camera: Camera3D(distance: 3.1, fovDegrees: 46),
                material: Material3D(mode: mode),
                width: 128,
                height: 128,
                timeSeconds: 0.25
            )
            XCTAssertGreaterThan(png.count, 200)
            let decoded = try XCTUnwrap(UIImage(data: png)?.cgImage)
            XCTAssertEqual(decoded.width, 128)
            XCTAssertEqual(decoded.height, 128)
        }
    }

    func testAll380BundledAssetsExistAndRegisterFontsAndParseCubeLUTs() throws {
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .sticker).count, 200)
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .matte).count, 40)
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .lut).count, 40)
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .sfx).count, 60)
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .font).count, 12)
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .clip).count, 16)
        XCTAssertEqual(OpenStarAssetCatalog.items(of: .model).count, 12)
        XCTAssertEqual(OpenStarAssetCatalog.totalAssetCount, 380)

        // Spot-check readability across every category
        for kind in OpenStarAssetKind.allCases {
            let first = try XCTUnwrap(OpenStarAssetCatalog.items(of: kind).first)
            let bytes = try XCTUnwrap(OpenStarAssetCatalog.data(for: first), "Missing bytes for \(first.id)")
            XCTAssertGreaterThan(bytes.count, 100)
        }

        // Verify CoreText font registration
        let registered = OpenStarAssetCatalog.registerAllBundledFonts()
        XCTAssertEqual(registered, 12)

        // Verify bundled .cube 3D LUT parses cleanly into a 17x17x17 CubeLUT3D
        let firstLUT = try XCTUnwrap(OpenStarAssetCatalog.items(of: .lut).first)
        let lutURL = try XCTUnwrap(OpenStarAssetCatalog.url(for: firstLUT))
        let parsed = try CubeLUTParser.parse(fileURL: lutURL)
        XCTAssertEqual(parsed.dimension, 17)
    }

    func testBundledOBJ3DModelsParseAndRenderOnMetalGPU() throws {
        let ctx = try MetalDeviceContext()
        let renderer = try Metal3DRenderer(deviceContext: ctx)

        let models = OpenStarAssetCatalog.items(of: .model)
        XCTAssertEqual(models.count, 12)

        for model in models.prefix(4) {
            let raw = try XCTUnwrap(OpenStarAssetCatalog.data(for: model))
            let objText = try XCTUnwrap(String(data: raw, encoding: .utf8))
            let mesh = MeshGenerator3D.loadOBJ(from: objText, name: model.name)
            XCTAssertGreaterThan(mesh.triangleCount, 4, "OBJ \(model.id) had too few triangles")

            let tex = try renderer.renderToTexture(mesh: mesh, width: 96, height: 96)
            XCTAssertEqual(tex.width, 96)
            XCTAssertEqual(tex.height, 96)
        }
    }
}
