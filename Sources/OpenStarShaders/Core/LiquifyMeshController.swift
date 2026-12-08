import Foundation
import Metal
import OpenStarCore
import OpenStarMetal

/// Interactive touch-warp mesh editor and `.rg32Float` displacement texture uploader
/// backing Effect #17 (`liquifyMesh`).
public enum LiquifyMeshController {
    public static func applySmudgeStroke(
        on mesh: inout LiquifyMeshDisplacement,
        from start: NormalizedPoint,
        to end: NormalizedPoint,
        radius: Double,
        strength: Double
    ) {
        let safeRadius = max(0.01, radius)
        let clampedStrength = min(max(strength, 0.0), 1.0)
        let dx = end.x - start.x
        let dy = end.y - start.y
        guard abs(dx) > 1e-7 || abs(dy) > 1e-7 else { return }

        for row in 0..<mesh.rows {
            let v = Double(row) / Double(max(1, mesh.rows - 1))
            for col in 0..<mesh.columns {
                let u = Double(col) / Double(max(1, mesh.columns - 1))
                let dist = hypot(u - start.x, v - start.y)
                guard dist < safeRadius else { continue }

                let t = dist / safeRadius
                // Smooth cosine falloff from 1 at center to 0 at brush boundary
                let falloff = 0.5 * (1.0 + cos(t * .pi))
                let weight = falloff * clampedStrength

                let index = row * mesh.columns + col
                var current = mesh.deltas[index]
                current.x = min(max(current.x + dx * weight, -0.5), 0.5)
                current.y = min(max(current.y + dy * weight, -0.5), 0.5)
                mesh.deltas[index] = current
            }
        }
    }

    public static func applyRestoreStroke(
        on mesh: inout LiquifyMeshDisplacement,
        at point: NormalizedPoint,
        radius: Double,
        strength: Double
    ) {
        let safeRadius = max(0.01, radius)
        let clampedStrength = min(max(strength, 0.0), 1.0)

        for row in 0..<mesh.rows {
            let v = Double(row) / Double(max(1, mesh.rows - 1))
            for col in 0..<mesh.columns {
                let u = Double(col) / Double(max(1, mesh.columns - 1))
                let dist = hypot(u - point.x, v - point.y)
                guard dist < safeRadius else { continue }

                let t = dist / safeRadius
                let decay = 1.0 - 0.5 * (1.0 + cos(t * .pi)) * clampedStrength
                let index = row * mesh.columns + col
                mesh.deltas[index].x *= decay
                mesh.deltas[index].y *= decay
            }
        }
    }

    public static func makeDisplacementTexture(
        from mesh: LiquifyMeshDisplacement,
        device: any MTLDevice
    ) throws -> any MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rg32Float,
            width: mesh.columns,
            height: mesh.rows,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: mesh.columns, height: mesh.rows)
        }

        var floats = [Float](repeating: 0.0, count: mesh.columns * mesh.rows * 2)
        for i in 0..<min(mesh.deltas.count, mesh.columns * mesh.rows) {
            floats[i * 2] = Float(mesh.deltas[i].x)
            floats[i * 2 + 1] = Float(mesh.deltas[i].y)
        }

        floats.withUnsafeBytes { rawBytes in
            guard let ptr = rawBytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, mesh.columns, mesh.rows),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: mesh.columns * MemoryLayout<Float>.stride * 2
            )
        }
        return texture
    }
}
