import Foundation
import simd

/// Computes exact 8-DOF planar homography matrices for Effect #16 (Perspective Corner Pin / 4-Point Warp).
public enum PerspectiveHomography {
    /// Computes the projective matrix `H` mapping normalized destination pixel coordinates `(x, y)`
    /// back into source UV coordinates `(u, v)` such that:
    /// - `topLeft -> (0, 0)`
    /// - `topRight -> (1, 0)`
    /// - `bottomLeft -> (0, 1)`
    /// - `bottomRight -> (1, 1)`
    public static func computeDestinationToSource(
        topLeft: SIMD2<Float>,
        topRight: SIMD2<Float>,
        bottomLeft: SIMD2<Float>,
        bottomRight: SIMD2<Float>
    ) -> simd_float3x3 {
        let dst = [topLeft, topRight, bottomLeft, bottomRight]
        let src = [
            SIMD2<Float>(0, 0),
            SIMD2<Float>(1, 0),
            SIMD2<Float>(0, 1),
            SIMD2<Float>(1, 1)
        ]

        // Solve 8x8 linear system A * h = b in Double precision
        var matrix = [[Double]](repeating: [Double](repeating: 0.0, count: 9), count: 8)
        for i in 0..<4 {
            let x = Double(dst[i].x)
            let y = Double(dst[i].y)
            let u = Double(src[i].x)
            let v = Double(src[i].y)

            let r0 = i * 2
            matrix[r0] = [x, y, 1.0, 0.0, 0.0, 0.0, -u * x, -u * y, u]

            let r1 = i * 2 + 1
            matrix[r1] = [0.0, 0.0, 0.0, x, y, 1.0, -v * x, -v * y, v]
        }

        // Gaussian elimination with partial pivoting
        for col in 0..<8 {
            var pivotRow = col
            var maxAbs = abs(matrix[col][col])
            for row in (col + 1)..<8 {
                let val = abs(matrix[row][col])
                if val > maxAbs {
                    maxAbs = val
                    pivotRow = row
                }
            }
            guard maxAbs > 1e-10 else {
                return matrix_identity_float3x3
            }
            if pivotRow != col {
                matrix.swapAt(col, pivotRow)
            }

            let pivot = matrix[col][col]
            for j in col..<9 {
                matrix[col][j] /= pivot
            }

            for row in 0..<8 where row != col {
                let factor = matrix[row][col]
                if abs(factor) > 1e-12 {
                    for j in col..<9 {
                        matrix[row][j] -= factor * matrix[col][j]
                    }
                }
            }
        }

        let h0 = Float(matrix[0][8])
        let h1 = Float(matrix[1][8])
        let h2 = Float(matrix[2][8])
        let h3 = Float(matrix[3][8])
        let h4 = Float(matrix[4][8])
        let h5 = Float(matrix[5][8])
        let h6 = Float(matrix[6][8])
        let h7 = Float(matrix[7][8])

        return simd_float3x3(columns: (
            SIMD3<Float>(h0, h3, h6),
            SIMD3<Float>(h1, h4, h7),
            SIMD3<Float>(h2, h5, 1.0)
        ))
    }

    public static func project(_ matrix: simd_float3x3, point: SIMD2<Float>) -> SIMD2<Float>? {
        let p = simd_mul(matrix, SIMD3<Float>(point.x, point.y, 1.0))
        guard abs(p.z) > 1e-6 else { return nil }
        return SIMD2<Float>(p.x / p.z, p.y / p.z)
    }
}
