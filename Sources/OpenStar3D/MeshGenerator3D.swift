import Foundation
import simd

/// Procedural 3D mesh generator for all 24 Video Star 3D shapes plus Wavefront `.obj` loading.
public enum MeshGenerator3D: Sendable {

    /// Generates a watertight or double-sided UV-mapped 3D mesh for the given shape.
    public static func makeMesh(for shape: Mesh3DShape, timeSeconds: Float = 0) -> Mesh3D {
        switch shape {
        case .cube:
            return makeBox(name: shape.rawValue, sx: 1.35, sy: 1.35, sz: 1.35)
        case .roundedCube:
            return makeSuperellipsoid(name: shape.rawValue, segments: 24, rings: 16, power: 0.35, radius: 0.88)
        case .sphere:
            return makeSphere(name: shape.rawValue, segments: 32, rings: 20, radius: 0.95, hemisphere: false)
        case .hemisphere:
            return makeSphere(name: shape.rawValue, segments: 32, rings: 16, radius: 0.98, hemisphere: true)
        case .pyramid:
            return makeConeOrPyramid(name: shape.rawValue, sides: 4, radius: 1.0, height: 1.5)
        case .octahedron:
            return makeDoublePyramid(name: shape.rawValue, sides: 4, radius: 0.95, halfHeight: 1.05)
        case .icosahedron:
            return makeSphere(name: shape.rawValue, segments: 5, rings: 3, radius: 0.98, hemisphere: false)
        case .dodecahedron:
            return makeSphere(name: shape.rawValue, segments: 6, rings: 4, radius: 0.96, hemisphere: false)
        case .cylinder:
            return makeCylinder(name: shape.rawValue, sides: 32, radius: 0.78, height: 1.55)
        case .cone:
            return makeConeOrPyramid(name: shape.rawValue, sides: 28, radius: 0.92, height: 1.65)
        case .torus:
            return makeTorus(name: shape.rawValue, majorR: 0.72, minorR: 0.28, majorSegs: 36, minorSegs: 18)
        case .star3D:
            return makeExtrudedPolygon(name: shape.rawValue, points: star2DPoints(points: 5, outerR: 1.0, innerR: 0.44), depth: 0.34)
        case .heart3D:
            return makeExtrudedPolygon(name: shape.rawValue, points: heart2DPoints(samples: 40), depth: 0.36)
        case .diamond:
            return makeDoublePyramid(name: shape.rawValue, sides: 8, radius: 0.92, halfHeight: 1.05)
        case .prism:
            return makeCylinder(name: shape.rawValue, sides: 3, radius: 0.95, height: 1.45)
        case .phoneScreen:
            return makeBox(name: shape.rawValue, sx: 0.96, sy: 1.72, sz: 0.14)
        case .filmStrip:
            return makeCurvedStrip(name: shape.rawValue, radius: 1.25, arcRadians: .pi * 0.85, height: 1.15, segs: 28)
        case .carouselRing:
            return makeCurvedStrip(name: shape.rawValue, radius: 1.15, arcRadians: .pi * 1.98, height: 0.92, segs: 40)
        case .tunnel3D:
            return makeCylinder(name: shape.rawValue, sides: 28, radius: 1.25, height: 3.4, openEnded: true)
        case .wavePlane:
            return makeWavePlane(name: shape.rawValue, cols: 24, rows: 24, width: 1.85, height: 1.85, phase: timeSeconds * 3.5)
        case .pageCurl:
            return makePageCurl(name: shape.rawValue, cols: 24, rows: 20, width: 1.65, height: 1.85, curl: 0.55 + 0.35 * sin(timeSeconds * 1.8))
        case .shatterGrid:
            return makeShatterGrid(name: shape.rawValue, cols: 4, rows: 4, spread: 0.28 + 0.22 * abs(sin(timeSeconds * 1.5)))
        case .crystalShard:
            return makeDoublePyramid(name: shape.rawValue, sides: 6, radius: 0.62, halfHeight: 1.25)
        case .ribbonHelix:
            return makeRibbonHelix(name: shape.rawValue, turns: 2.2, segs: 72, radius: 0.78, ribbonWidth: 0.34, height: 1.85)
        }
    }

    /// Parses a standard Wavefront `.obj` string (supporting `v`, `vn`, `vt`, `f` with triangle/quad fan triangulation).
    public static func loadOBJ(from text: String, name: String = "custom_obj") -> Mesh3D {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var vertices: [Vertex3D] = []
        var indices: [UInt32] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard let head = parts.first else { continue }

            if head == "v", parts.count >= 4,
               let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) {
                positions.append(SIMD3<Float>(x, y, z))
            } else if head == "vn", parts.count >= 4,
                      let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) {
                normals.append(simd_normalize(SIMD3<Float>(x, y, z)))
            } else if head == "vt", parts.count >= 3,
                      let u = Float(parts[1]), let v = Float(parts[2]) {
                uvs.append(SIMD2<Float>(u, 1.0 - v))
            } else if head == "f", parts.count >= 4 {
                var faceVerts: [Vertex3D] = []
                for token in parts.dropFirst() {
                    let comps = token.split(separator: "/", omittingEmptySubsequences: false)
                    let vi = Int(comps[0]) ?? 1
                    let pIdx = vi > 0 ? vi - 1 : positions.count + vi
                    guard pIdx >= 0 && pIdx < positions.count else { continue }
                    let p = positions[pIdx]

                    var uv = SIMD2<Float>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5)
                    if comps.count > 1, !comps[1].isEmpty, let ti = Int(comps[1]) {
                        let tIdx = ti > 0 ? ti - 1 : uvs.count + ti
                        if tIdx >= 0 && tIdx < uvs.count { uv = uvs[tIdx] }
                    }

                    var n = SIMD3<Float>(0, 0, 1)
                    if comps.count > 2, !comps[2].isEmpty, let ni = Int(comps[2]) {
                        let nIdx = ni > 0 ? ni - 1 : normals.count + ni
                        if nIdx >= 0 && nIdx < normals.count { n = normals[nIdx] }
                    }

                    faceVerts.append(Vertex3D(
                        position: SIMD4<Float>(p.x, p.y, p.z, 1.0),
                        normal: SIMD4<Float>(n.x, n.y, n.z, 0.0),
                        uv: uv
                    ))
                }
                guard faceVerts.count >= 3 else { continue }
                // Compute flat normal if normals weren't provided
                if normals.isEmpty {
                    let a = SIMD3<Float>(faceVerts[0].position.x, faceVerts[0].position.y, faceVerts[0].position.z)
                    let b = SIMD3<Float>(faceVerts[1].position.x, faceVerts[1].position.y, faceVerts[1].position.z)
                    let c = SIMD3<Float>(faceVerts[2].position.x, faceVerts[2].position.y, faceVerts[2].position.z)
                    let fn = simd_normalize(simd_cross(b - a, c - a))
                    let safeN = fn.x.isNaN ? SIMD3<Float>(0, 0, 1) : fn
                    for idx in faceVerts.indices {
                        faceVerts[idx].normal = SIMD4<Float>(safeN.x, safeN.y, safeN.z, 0.0)
                    }
                }
                let base = UInt32(vertices.count)
                vertices.append(contentsOf: faceVerts)
                for i in 1..<(faceVerts.count - 1) {
                    indices.append(base)
                    indices.append(base + UInt32(i))
                    indices.append(base + UInt32(i + 1))
                }
            }
        }

        if vertices.isEmpty {
            return makeBox(name: name, sx: 1.2, sy: 1.2, sz: 1.2)
        }
        return Mesh3D(name: name, vertices: vertices, indices: indices)
    }

    // MARK: - Procedural Builders

    private static func makeBox(name: String, sx: Float, sy: Float, sz: Float) -> Mesh3D {
        let hx = sx * 0.5, hy = sy * 0.5, hz = sz * 0.5
        var v: [Vertex3D] = []
        var idx: [UInt32] = []

        func addQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ n: SIMD3<Float>, facet: Float) {
            let base = UInt32(v.count)
            let nv = SIMD4<Float>(n.x, n.y, n.z, 0)
            v.append(Vertex3D(position: SIMD4<Float>(a.x, a.y, a.z, 1), normal: nv, uv: SIMD2<Float>(0, 1), facetID: facet))
            v.append(Vertex3D(position: SIMD4<Float>(b.x, b.y, b.z, 1), normal: nv, uv: SIMD2<Float>(1, 1), facetID: facet))
            v.append(Vertex3D(position: SIMD4<Float>(c.x, c.y, c.z, 1), normal: nv, uv: SIMD2<Float>(1, 0), facetID: facet))
            v.append(Vertex3D(position: SIMD4<Float>(d.x, d.y, d.z, 1), normal: nv, uv: SIMD2<Float>(0, 0), facetID: facet))
            idx.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }

        addQuad(.init(-hx, -hy, hz), .init(hx, -hy, hz), .init(hx, hy, hz), .init(-hx, hy, hz), .init(0, 0, 1), facet: 0)
        addQuad(.init(hx, -hy, -hz), .init(-hx, -hy, -hz), .init(-hx, hy, -hz), .init(hx, hy, -hz), .init(0, 0, -1), facet: 1)
        addQuad(.init(hx, -hy, hz), .init(hx, -hy, -hz), .init(hx, hy, -hz), .init(hx, hy, hz), .init(1, 0, 0), facet: 2)
        addQuad(.init(-hx, -hy, -hz), .init(-hx, -hy, hz), .init(-hx, hy, hz), .init(-hx, hy, -hz), .init(-1, 0, 0), facet: 3)
        addQuad(.init(-hx, hy, hz), .init(hx, hy, hz), .init(hx, hy, -hz), .init(-hx, hy, -hz), .init(0, 1, 0), facet: 4)
        addQuad(.init(-hx, -hy, -hz), .init(hx, -hy, -hz), .init(hx, -hy, hz), .init(-hx, -hy, hz), .init(0, -1, 0), facet: 5)
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeSphere(name: String, segments: Int, rings: Int, radius: Float, hemisphere: Bool) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let maxPhi: Float = hemisphere ? (.pi * 0.55) : .pi

        for r in 0...rings {
            let vFrac = Float(r) / Float(rings)
            let phi = vFrac * maxPhi
            let sp = sin(phi), cp = cos(phi)
            for s in 0...segments {
                let uFrac = Float(s) / Float(segments)
                let theta = uFrac * (.pi * 2.0)
                let nx = sp * cos(theta)
                let ny = cp
                let nz = sp * sin(theta)
                v.append(Vertex3D(
                    position: SIMD4<Float>(nx * radius, ny * radius, nz * radius, 1),
                    normal: SIMD4<Float>(nx, ny, nz, 0),
                    uv: SIMD2<Float>(uFrac, vFrac)
                ))
            }
        }
        let stride = segments + 1
        for r in 0..<rings {
            for s in 0..<segments {
                let a = UInt32(r * stride + s)
                let b = UInt32(a + 1)
                let c = UInt32((r + 1) * stride + s)
                let d = UInt32(c + 1)
                idx.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeSuperellipsoid(name: String, segments: Int, rings: Int, power: Float, radius: Float) -> Mesh3D {
        func spow(_ val: Float, _ p: Float) -> Float {
            (val < 0 ? -1 : 1) * pow(abs(val), p)
        }
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        for r in 0...rings {
            let vf = Float(r) / Float(rings)
            let phi = (vf - 0.5) * .pi
            for s in 0...segments {
                let uf = Float(s) / Float(segments)
                let theta = uf * .pi * 2.0
                let x = radius * spow(cos(phi), power) * spow(cos(theta), power)
                let y = radius * spow(sin(phi), power)
                let z = radius * spow(cos(phi), power) * spow(sin(theta), power)
                let n = simd_normalize(SIMD3<Float>(x, y, z))
                let safeN = n.x.isNaN ? SIMD3<Float>(0, 1, 0) : n
                v.append(Vertex3D(position: SIMD4<Float>(x, y, z, 1), normal: SIMD4<Float>(safeN.x, safeN.y, safeN.z, 0), uv: SIMD2<Float>(uf, vf)))
            }
        }
        let stride = segments + 1
        for r in 0..<rings {
            for s in 0..<segments {
                let a = UInt32(r * stride + s)
                let b = a + 1
                let c = UInt32((r + 1) * stride + s)
                let d = c + 1
                idx.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeCylinder(name: String, sides: Int, radius: Float, height: Float, openEnded: Bool = false) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let hy = height * 0.5

        for s in 0...sides {
            let uf = Float(s) / Float(sides)
            let th = uf * .pi * 2.0
            let cx = cos(th), cz = sin(th)
            v.append(Vertex3D(position: SIMD4<Float>(cx * radius, hy, cz * radius, 1), normal: SIMD4<Float>(cx, 0, cz, 0), uv: SIMD2<Float>(uf, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(cx * radius, -hy, cz * radius, 1), normal: SIMD4<Float>(cx, 0, cz, 0), uv: SIMD2<Float>(uf, 1)))
        }
        for s in 0..<sides {
            let a = UInt32(s * 2)
            let b = a + 1
            let c = a + 2
            let d = a + 3
            idx.append(contentsOf: [a, b, c, c, b, d])
        }

        if !openEnded {
            let topCenter = UInt32(v.count)
            v.append(Vertex3D(position: SIMD4<Float>(0, hy, 0, 1), normal: SIMD4<Float>(0, 1, 0, 0), uv: SIMD2<Float>(0.5, 0.5)))
            for s in 0..<sides {
                let th0 = Float(s) / Float(sides) * .pi * 2.0
                let th1 = Float(s + 1) / Float(sides) * .pi * 2.0
                let i0 = UInt32(v.count)
                v.append(Vertex3D(position: SIMD4<Float>(cos(th0) * radius, hy, sin(th0) * radius, 1), normal: SIMD4<Float>(0, 1, 0, 0), uv: SIMD2<Float>(0.5 + 0.5 * cos(th0), 0.5 + 0.5 * sin(th0))))
                v.append(Vertex3D(position: SIMD4<Float>(cos(th1) * radius, hy, sin(th1) * radius, 1), normal: SIMD4<Float>(0, 1, 0, 0), uv: SIMD2<Float>(0.5 + 0.5 * cos(th1), 0.5 + 0.5 * sin(th1))))
                idx.append(contentsOf: [topCenter, i0 + 1, i0])
            }
            let botCenter = UInt32(v.count)
            v.append(Vertex3D(position: SIMD4<Float>(0, -hy, 0, 1), normal: SIMD4<Float>(0, -1, 0, 0), uv: SIMD2<Float>(0.5, 0.5)))
            for s in 0..<sides {
                let th0 = Float(s) / Float(sides) * .pi * 2.0
                let th1 = Float(s + 1) / Float(sides) * .pi * 2.0
                let i0 = UInt32(v.count)
                v.append(Vertex3D(position: SIMD4<Float>(cos(th0) * radius, -hy, sin(th0) * radius, 1), normal: SIMD4<Float>(0, -1, 0, 0), uv: SIMD2<Float>(0.5 + 0.5 * cos(th0), 0.5 + 0.5 * sin(th0))))
                v.append(Vertex3D(position: SIMD4<Float>(cos(th1) * radius, -hy, sin(th1) * radius, 1), normal: SIMD4<Float>(0, -1, 0, 0), uv: SIMD2<Float>(0.5 + 0.5 * cos(th1), 0.5 + 0.5 * sin(th1))))
                idx.append(contentsOf: [botCenter, i0, i0 + 1])
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeConeOrPyramid(name: String, sides: Int, radius: Float, height: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let hy = height * 0.5
        let apex = SIMD3<Float>(0, hy, 0)

        for s in 0..<sides {
            let th0 = Float(s) / Float(sides) * .pi * 2.0
            let th1 = Float(s + 1) / Float(sides) * .pi * 2.0
            let p0 = SIMD3<Float>(cos(th0) * radius, -hy, sin(th0) * radius)
            let p1 = SIMD3<Float>(cos(th1) * radius, -hy, sin(th1) * radius)
            let n = simd_normalize(simd_cross(p1 - apex, p0 - apex))
            let base = UInt32(v.count)
            v.append(Vertex3D(position: SIMD4<Float>(apex.x, apex.y, apex.z, 1), normal: SIMD4<Float>(n.x, n.y, n.z, 0), uv: SIMD2<Float>(0.5, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(p0.x, p0.y, p0.z, 1), normal: SIMD4<Float>(n.x, n.y, n.z, 0), uv: SIMD2<Float>(0, 1)))
            v.append(Vertex3D(position: SIMD4<Float>(p1.x, p1.y, p1.z, 1), normal: SIMD4<Float>(n.x, n.y, n.z, 0), uv: SIMD2<Float>(1, 1)))
            idx.append(contentsOf: [base, base + 2, base + 1])
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeDoublePyramid(name: String, sides: Int, radius: Float, halfHeight: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let top = SIMD3<Float>(0, halfHeight, 0)
        let bot = SIMD3<Float>(0, -halfHeight, 0)

        for s in 0..<sides {
            let th0 = Float(s) / Float(sides) * .pi * 2.0
            let th1 = Float(s + 1) / Float(sides) * .pi * 2.0
            let p0 = SIMD3<Float>(cos(th0) * radius, 0, sin(th0) * radius)
            let p1 = SIMD3<Float>(cos(th1) * radius, 0, sin(th1) * radius)

            let nt = simd_normalize(simd_cross(p1 - top, p0 - top))
            let b0 = UInt32(v.count)
            v.append(Vertex3D(position: SIMD4<Float>(top.x, top.y, top.z, 1), normal: SIMD4<Float>(nt.x, nt.y, nt.z, 0), uv: SIMD2<Float>(0.5, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(p0.x, p0.y, p0.z, 1), normal: SIMD4<Float>(nt.x, nt.y, nt.z, 0), uv: SIMD2<Float>(0, 0.5)))
            v.append(Vertex3D(position: SIMD4<Float>(p1.x, p1.y, p1.z, 1), normal: SIMD4<Float>(nt.x, nt.y, nt.z, 0), uv: SIMD2<Float>(1, 0.5)))
            idx.append(contentsOf: [b0, b0 + 2, b0 + 1])

            let nb = simd_normalize(simd_cross(p0 - bot, p1 - bot))
            let b1 = UInt32(v.count)
            v.append(Vertex3D(position: SIMD4<Float>(bot.x, bot.y, bot.z, 1), normal: SIMD4<Float>(nb.x, nb.y, nb.z, 0), uv: SIMD2<Float>(0.5, 1)))
            v.append(Vertex3D(position: SIMD4<Float>(p0.x, p0.y, p0.z, 1), normal: SIMD4<Float>(nb.x, nb.y, nb.z, 0), uv: SIMD2<Float>(0, 0.5)))
            v.append(Vertex3D(position: SIMD4<Float>(p1.x, p1.y, p1.z, 1), normal: SIMD4<Float>(nb.x, nb.y, nb.z, 0), uv: SIMD2<Float>(1, 0.5)))
            idx.append(contentsOf: [b1, b1 + 1, b1 + 2])
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeTorus(name: String, majorR: Float, minorR: Float, majorSegs: Int, minorSegs: Int) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        for i in 0...majorSegs {
            let uf = Float(i) / Float(majorSegs)
            let u = uf * .pi * 2.0
            let cu = cos(u), su = sin(u)
            for j in 0...minorSegs {
                let vf = Float(j) / Float(minorSegs)
                let w = vf * .pi * 2.0
                let cw = cos(w), sw = sin(w)
                let x = (majorR + minorR * cw) * cu
                let y = minorR * sw
                let z = (majorR + minorR * cw) * su
                let nx = cw * cu, ny = sw, nz = cw * su
                v.append(Vertex3D(position: SIMD4<Float>(x, y, z, 1), normal: SIMD4<Float>(nx, ny, nz, 0), uv: SIMD2<Float>(uf, vf)))
            }
        }
        let stride = minorSegs + 1
        for i in 0..<majorSegs {
            for j in 0..<minorSegs {
                let a = UInt32(i * stride + j)
                let b = a + 1
                let c = UInt32((i + 1) * stride + j)
                let d = c + 1
                idx.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func star2DPoints(points: Int, outerR: Float, innerR: Float) -> [SIMD2<Float>] {
        let total = points * 2
        return (0..<total).map { i in
            let angle = (Float(i) / Float(total)) * .pi * 2.0 + .pi * 0.5
            let r = (i % 2 == 0) ? outerR : innerR
            return SIMD2<Float>(cos(angle) * r, sin(angle) * r)
        }
    }

    private static func heart2DPoints(samples: Int) -> [SIMD2<Float>] {
        (0..<samples).map { i in
            let t = (Float(i) / Float(samples)) * .pi * 2.0
            let x = 16.0 * pow(sin(t), 3)
            let y = 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)
            return SIMD2<Float>(x / 17.5, y / 17.5)
        }
    }

    private static func makeExtrudedPolygon(name: String, points: [SIMD2<Float>], depth: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let hz = depth * 0.5
        let nPts = points.count

        // Front cap fan
        let frontCenter = UInt32(v.count)
        v.append(Vertex3D(position: SIMD4<Float>(0, 0, hz, 1), normal: SIMD4<Float>(0, 0, 1, 0), uv: SIMD2<Float>(0.5, 0.5)))
        for p in points {
            v.append(Vertex3D(position: SIMD4<Float>(p.x, p.y, hz, 1), normal: SIMD4<Float>(0, 0, 1, 0), uv: SIMD2<Float>(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5)))
        }
        for i in 0..<nPts {
            let a = frontCenter + 1 + UInt32(i)
            let b = frontCenter + 1 + UInt32((i + 1) % nPts)
            idx.append(contentsOf: [frontCenter, a, b])
        }

        // Back cap fan
        let backCenter = UInt32(v.count)
        v.append(Vertex3D(position: SIMD4<Float>(0, 0, -hz, 1), normal: SIMD4<Float>(0, 0, -1, 0), uv: SIMD2<Float>(0.5, 0.5)))
        for p in points {
            v.append(Vertex3D(position: SIMD4<Float>(p.x, p.y, -hz, 1), normal: SIMD4<Float>(0, 0, -1, 0), uv: SIMD2<Float>(0.5 - p.x * 0.5, 0.5 - p.y * 0.5)))
        }
        for i in 0..<nPts {
            let a = backCenter + 1 + UInt32(i)
            let b = backCenter + 1 + UInt32((i + 1) % nPts)
            idx.append(contentsOf: [backCenter, b, a])
        }

        // Extruded side walls
        for i in 0..<nPts {
            let p0 = points[i]
            let p1 = points[(i + 1) % nPts]
            let edge = p1 - p0
            let sn = simd_normalize(SIMD3<Float>(edge.y, -edge.x, 0))
            let nv = SIMD4<Float>(sn.x, sn.y, sn.z, 0)
            let base = UInt32(v.count)
            let u0 = Float(i) / Float(nPts)
            let u1 = Float(i + 1) / Float(nPts)
            v.append(Vertex3D(position: SIMD4<Float>(p0.x, p0.y, hz, 1), normal: nv, uv: SIMD2<Float>(u0, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(p1.x, p1.y, hz, 1), normal: nv, uv: SIMD2<Float>(u1, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(p1.x, p1.y, -hz, 1), normal: nv, uv: SIMD2<Float>(u1, 1)))
            v.append(Vertex3D(position: SIMD4<Float>(p0.x, p0.y, -hz, 1), normal: nv, uv: SIMD2<Float>(u0, 1)))
            idx.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeCurvedStrip(name: String, radius: Float, arcRadians: Float, height: Float, segs: Int) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let hy = height * 0.5
        for s in 0...segs {
            let uf = Float(s) / Float(segs)
            let a = (uf - 0.5) * arcRadians
            let x = sin(a) * radius
            let z = cos(a) * radius - radius * 0.4
            let nx = sin(a), nz = cos(a)
            v.append(Vertex3D(position: SIMD4<Float>(x, hy, z, 1), normal: SIMD4<Float>(nx, 0, nz, 0), uv: SIMD2<Float>(uf, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(x, -hy, z, 1), normal: SIMD4<Float>(nx, 0, nz, 0), uv: SIMD2<Float>(uf, 1)))
        }
        for s in 0..<segs {
            let a = UInt32(s * 2)
            idx.append(contentsOf: [a, a + 1, a + 2, a + 2, a + 1, a + 3])
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeWavePlane(name: String, cols: Int, rows: Int, width: Float, height: Float, phase: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        for r in 0...rows {
            let vf = Float(r) / Float(rows)
            let y = (0.5 - vf) * height
            for c in 0...cols {
                let uf = Float(c) / Float(cols)
                let x = (uf - 0.5) * width
                let z = sin(x * 3.4 + phase) * 0.24 * cos(y * 1.6)
                let dzdx = 3.4 * 0.24 * cos(x * 3.4 + phase) * cos(y * 1.6)
                let n = simd_normalize(SIMD3<Float>(-dzdx, 0, 1))
                v.append(Vertex3D(position: SIMD4<Float>(x, y, z, 1), normal: SIMD4<Float>(n.x, n.y, n.z, 0), uv: SIMD2<Float>(uf, vf)))
            }
        }
        let stride = cols + 1
        for r in 0..<rows {
            for c in 0..<cols {
                let a = UInt32(r * stride + c)
                let b = a + 1
                let cc = UInt32((r + 1) * stride + c)
                let d = cc + 1
                idx.append(contentsOf: [a, cc, b, b, cc, d])
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makePageCurl(name: String, cols: Int, rows: Int, width: Float, height: Float, curl: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let curlR: Float = 0.42
        for r in 0...rows {
            let vf = Float(r) / Float(rows)
            let y = (0.5 - vf) * height
            for c in 0...cols {
                let uf = Float(c) / Float(cols)
                let xRaw = (uf - 0.5) * width
                let pivot = (0.5 - curl) * width
                var x = xRaw
                var z: Float = 0
                var nx: Float = 0, nz: Float = 1
                if xRaw > pivot {
                    let dist = xRaw - pivot
                    let ang = min(dist / curlR, .pi * 1.35)
                    x = pivot + sin(ang) * curlR
                    z = (1.0 - cos(ang)) * curlR
                    nx = -sin(ang)
                    nz = cos(ang)
                }
                v.append(Vertex3D(position: SIMD4<Float>(x, y, z, 1), normal: SIMD4<Float>(nx, 0, nz, 0), uv: SIMD2<Float>(uf, vf)))
            }
        }
        let stride = cols + 1
        for r in 0..<rows {
            for c in 0..<cols {
                let a = UInt32(r * stride + c)
                let b = a + 1
                let cc = UInt32((r + 1) * stride + c)
                let d = cc + 1
                idx.append(contentsOf: [a, cc, b, b, cc, d])
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeShatterGrid(name: String, cols: Int, rows: Int, spread: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        let w: Float = 1.65, h: Float = 1.65
        let cw = w / Float(cols), ch = h / Float(rows)
        var facet: Float = 0

        for r in 0..<rows {
            for c in 0..<cols {
                let u0 = Float(c) / Float(cols), u1 = Float(c + 1) / Float(cols)
                let v0 = Float(r) / Float(rows), v1 = Float(r + 1) / Float(rows)
                let cx = ((u0 + u1) * 0.5 - 0.5) * w
                let cy = (0.5 - (v0 + v1) * 0.5) * h
                let explodeX = cx * spread
                let explodeY = cy * spread
                let explodeZ = sin(facet * 2.13) * spread * 1.35
                let tilt = cos(facet * 1.7) * spread * 0.7

                let base = UInt32(v.count)
                let n = simd_normalize(SIMD3<Float>(sin(tilt), 0, cos(tilt)))
                let nv = SIMD4<Float>(n.x, n.y, n.z, 0)
                let dx = cw * 0.46, dy = ch * 0.46
                v.append(Vertex3D(position: SIMD4<Float>(cx + explodeX - dx, cy + explodeY + dy, explodeZ + tilt * dx, 1), normal: nv, uv: SIMD2<Float>(u0, v0), facetID: facet))
                v.append(Vertex3D(position: SIMD4<Float>(cx + explodeX + dx, cy + explodeY + dy, explodeZ - tilt * dx, 1), normal: nv, uv: SIMD2<Float>(u1, v0), facetID: facet))
                v.append(Vertex3D(position: SIMD4<Float>(cx + explodeX + dx, cy + explodeY - dy, explodeZ - tilt * dx, 1), normal: nv, uv: SIMD2<Float>(u1, v1), facetID: facet))
                v.append(Vertex3D(position: SIMD4<Float>(cx + explodeX - dx, cy + explodeY - dy, explodeZ + tilt * dx, 1), normal: nv, uv: SIMD2<Float>(u0, v1), facetID: facet))
                idx.append(contentsOf: [base, base + 3, base + 1, base + 1, base + 3, base + 2])
                facet += 1
            }
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }

    private static func makeRibbonHelix(name: String, turns: Float, segs: Int, radius: Float, ribbonWidth: Float, height: Float) -> Mesh3D {
        var v: [Vertex3D] = []
        var idx: [UInt32] = []
        for s in 0...segs {
            let uf = Float(s) / Float(segs)
            let ang = uf * turns * .pi * 2.0
            let yMid = (0.5 - uf) * height
            let x = cos(ang) * radius
            let z = sin(ang) * radius
            let nx = cos(ang), nz = sin(ang)
            v.append(Vertex3D(position: SIMD4<Float>(x, yMid + ribbonWidth * 0.5, z, 1), normal: SIMD4<Float>(nx, 0, nz, 0), uv: SIMD2<Float>(uf * 3.0, 0)))
            v.append(Vertex3D(position: SIMD4<Float>(x, yMid - ribbonWidth * 0.5, z, 1), normal: SIMD4<Float>(nx, 0, nz, 0), uv: SIMD2<Float>(uf * 3.0, 1)))
        }
        for s in 0..<segs {
            let a = UInt32(s * 2)
            idx.append(contentsOf: [a, a + 1, a + 2, a + 2, a + 1, a + 3])
        }
        return Mesh3D(name: name, vertices: v, indices: idx)
    }
}
