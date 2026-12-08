import Foundation
import CoreGraphics
import Metal
import OpenStarCore
import OpenStarMetal
import OpenStarMotion

/// Evaluates, resamples, morphs, and builds `CGPath` geometry for `BezierPenMaskConfig` tracks.
public enum BezierPenPathEngine {
    public static func interpolatePath(
        _ property: AnimatableProperty<BezierPenPathSnapshot>,
        at time: MediaTime,
        evaluator: any EasingEvaluator = PrecisionEasingEvaluator()
    ) -> BezierPenPathSnapshot {
        let kfs = property.keyframes
        guard let first = kfs.first else {
            return property.baseValue
        }
        if time <= first.time || kfs.count == 1 {
            return first.value
        }
        guard let last = kfs.last, time < last.time else {
            return kfs[kfs.count - 1].value
        }

        for idx in 0..<(kfs.count - 1) {
            let k0 = kfs[idx]
            let k1 = kfs[idx + 1]
            if time >= k0.time && time <= k1.time {
                let span = (k1.time - k0.time).seconds
                guard span > 1e-9 else { return k1.value }
                let rawT = (time - k0.time).seconds / span
                let u = evaluator.evaluate(easing: k0.easingOut, t: rawT)
                return interpolateSnapshots(k0.value, k1.value, t: u)
            }
        }
        return last.value
    }

    public static func interpolateSnapshots(
        _ a: BezierPenPathSnapshot,
        _ b: BezierPenPathSnapshot,
        t: Double
    ) -> BezierPenPathSnapshot {
        if a.vertices.isEmpty { return b }
        if b.vertices.isEmpty { return a }

        let targetCount = max(a.vertices.count, b.vertices.count)
        let normA = a.vertices.count == targetCount ? a : resample(a, toVertexCount: targetCount)
        let normB = b.vertices.count == targetCount ? b : resample(b, toVertexCount: targetCount)

        var blended: [BezierMaskVertex] = []
        blended.reserveCapacity(targetCount)
        for i in 0..<targetCount {
            let va = normA.vertices[i]
            let vb = normB.vertices[i]
            blended.append(
                BezierMaskVertex(
                    position: NormalizedPoint(
                        x: va.position.x + (vb.position.x - va.position.x) * t,
                        y: va.position.y + (vb.position.y - va.position.y) * t
                    ),
                    inTangent: Vector2D(
                        x: va.inTangent.x + (vb.inTangent.x - va.inTangent.x) * t,
                        y: va.inTangent.y + (vb.inTangent.y - va.inTangent.y) * t
                    ),
                    outTangent: Vector2D(
                        x: va.outTangent.x + (vb.outTangent.x - va.outTangent.x) * t,
                        y: va.outTangent.y + (vb.outTangent.y - va.outTangent.y) * t
                    )
                )
            )
        }
        return BezierPenPathSnapshot(vertices: blended, isClosed: t < 0.5 ? a.isClosed : b.isClosed)
    }

    /// Resamples a Bezier path along cumulative contour arc length to `targetCount` vertices
    /// so mismatched keyframe paths morph smoothly without snapping or crashing.
    public static func resample(
        _ snapshot: BezierPenPathSnapshot,
        toVertexCount targetCount: Int
    ) -> BezierPenPathSnapshot {
        let count = max(1, targetCount)
        guard !snapshot.vertices.isEmpty else {
            return snapshot
        }
        if snapshot.vertices.count == 1 {
            return BezierPenPathSnapshot(
                vertices: Array(repeating: snapshot.vertices[0], count: count),
                isClosed: snapshot.isClosed
            )
        }
        if snapshot.vertices.count == count {
            return snapshot
        }

        let verts = snapshot.vertices
        let segCount = snapshot.isClosed ? verts.count : (verts.count - 1)
        let subSteps = 16

        var sampledPoints: [NormalizedPoint] = []
        sampledPoints.reserveCapacity(segCount * subSteps + 1)

        for seg in 0..<segCount {
            let v0 = verts[seg]
            let v1 = verts[(seg + 1) % verts.count]
            let p0 = v0.position
            let c1 = NormalizedPoint(x: p0.x + v0.outTangent.x, y: p0.y + v0.outTangent.y)
            let p3 = v1.position
            let c2 = NormalizedPoint(x: p3.x + v1.inTangent.x, y: p3.y + v1.inTangent.y)

            let startStep = (seg == 0) ? 0 : 1
            for step in startStep...subSteps {
                let u = Double(step) / Double(subSteps)
                sampledPoints.append(evalCubic(p0: p0, c1: c1, c2: c2, p3: p3, t: u))
            }
        }

        var lengths = [Double](repeating: 0.0, count: sampledPoints.count)
        for i in 1..<sampledPoints.count {
            let dx = sampledPoints[i].x - sampledPoints[i - 1].x
            let dy = sampledPoints[i].y - sampledPoints[i - 1].y
            lengths[i] = lengths[i - 1] + hypot(dx, dy)
        }
        let totalLen = max(1e-9, lengths.last ?? 1.0)

        var outputVerts: [BezierMaskVertex] = []
        outputVerts.reserveCapacity(count)

        let divisor = snapshot.isClosed ? Double(count) : Double(max(1, count - 1))
        for i in 0..<count {
            let targetDist = (Double(i) / divisor) * totalLen
            let pt = samplePolyline(points: sampledPoints, lengths: lengths, at: targetDist)
            outputVerts.append(BezierMaskVertex(position: pt))
        }
        return BezierPenPathSnapshot(vertices: outputVerts, isClosed: snapshot.isClosed)
    }

    public static func buildCGPath(
        from snapshot: BezierPenPathSnapshot,
        pixelSize: PixelSize,
        flipYForBitmapCGContext: Bool = true
    ) -> CGPath {
        let path = CGMutablePath()
        let verts = snapshot.vertices
        guard !verts.isEmpty else { return path }

        let w = Double(pixelSize.width)
        let h = Double(pixelSize.height)
        func toCG(_ pt: NormalizedPoint) -> CGPoint {
            let yNorm = flipYForBitmapCGContext ? (1.0 - pt.y) : pt.y
            return CGPoint(x: pt.x * w, y: yNorm * h)
        }

        path.move(to: toCG(verts[0].position))
        if verts.count == 1 {
            return path
        }

        let segCount = snapshot.isClosed ? verts.count : (verts.count - 1)
        for idx in 0..<segCount {
            let v0 = verts[idx]
            let v1 = verts[(idx + 1) % verts.count]
            let c1 = toCG(NormalizedPoint(x: v0.position.x + v0.outTangent.x, y: v0.position.y + v0.outTangent.y))
            let c2 = toCG(NormalizedPoint(x: v1.position.x + v1.inTangent.x, y: v1.position.y + v1.inTangent.y))
            let endPt = toCG(v1.position)

            let hasCurve = abs(v0.outTangent.x) > 1e-6 || abs(v0.outTangent.y) > 1e-6 ||
                           abs(v1.inTangent.x) > 1e-6 || abs(v1.inTangent.y) > 1e-6
            if hasCurve {
                path.addCurve(to: endPt, control1: c1, control2: c2)
            } else {
                path.addLine(to: endPt)
            }
        }
        if snapshot.isClosed {
            path.closeSubpath()
        }
        return path
    }

    /// CPU containment query in normalized `[0, 1]` coordinates (independent of GPU hardware).
    public static func containsPoint(_ point: NormalizedPoint, in snapshot: BezierPenPathSnapshot) -> Bool {
        guard snapshot.isClosed, snapshot.vertices.count >= 3 else { return false }
        let unitPath = buildCGPath(
            from: snapshot,
            pixelSize: PixelSize(width: 1000, height: 1000),
            flipYForBitmapCGContext: false
        )
        return unitPath.contains(CGPoint(x: point.x * 1000.0, y: point.y * 1000.0))
    }

    private static func evalCubic(
        p0: NormalizedPoint,
        c1: NormalizedPoint,
        c2: NormalizedPoint,
        p3: NormalizedPoint,
        t: Double
    ) -> NormalizedPoint {
        let omt = 1.0 - t
        let w0 = omt * omt * omt
        let w1 = 3.0 * omt * omt * t
        let w2 = 3.0 * omt * t * t
        let w3 = t * t * t
        return NormalizedPoint(
            x: w0 * p0.x + w1 * c1.x + w2 * c2.x + w3 * p3.x,
            y: w0 * p0.y + w1 * c1.y + w2 * c2.y + w3 * p3.y
        )
    }

    private static func samplePolyline(
        points: [NormalizedPoint],
        lengths: [Double],
        at targetDist: Double
    ) -> NormalizedPoint {
        guard let first = points.first, let last = points.last else { return .center }
        if targetDist <= 0.0 { return first }
        if targetDist >= (lengths.last ?? 0.0) { return last }

        for idx in 0..<(lengths.count - 1) {
            let d0 = lengths[idx]
            let d1 = lengths[idx + 1]
            if targetDist >= d0 && targetDist <= d1 {
                let span = d1 - d0
                guard span > 1e-9 else { return points[idx] }
                let u = (targetDist - d0) / span
                let p0 = points[idx]
                let p1 = points[idx + 1]
                return NormalizedPoint(x: p0.x + (p1.x - p0.x) * u, y: p0.y + (p1.y - p0.y) * u)
            }
        }
        return last
    }
}

/// Interactive pen-tool state machine for adding, moving, curve-sculpting, and keyframing Bezier masks.
public struct BezierPenEditorSession: Sendable, Hashable {
    public var snapshot: BezierPenPathSnapshot
    public var selectedVertexIndex: Int?

    public init(snapshot: BezierPenPathSnapshot = BezierPenPathSnapshot()) {
        self.snapshot = snapshot
        self.selectedVertexIndex = snapshot.vertices.isEmpty ? nil : 0
    }

    public mutating func addVertex(
        at position: NormalizedPoint,
        inTangent: Vector2D = .zero,
        outTangent: Vector2D = .zero
    ) {
        snapshot.vertices.append(
            BezierMaskVertex(position: position, inTangent: inTangent, outTangent: outTangent)
        )
        selectedVertexIndex = snapshot.vertices.count - 1
    }

    public mutating func insertVertex(
        onSegment segmentIndex: Int,
        t: Double = 0.5
    ) {
        let count = snapshot.vertices.count
        guard count >= 2, segmentIndex >= 0 else { return }
        let maxSeg = snapshot.isClosed ? count - 1 : count - 2
        guard segmentIndex <= maxSeg else { return }

        let u = min(max(t, 0.05), 0.95)
        let i0 = segmentIndex
        let i1 = (segmentIndex + 1) % count
        let v0 = snapshot.vertices[i0]
        let v1 = snapshot.vertices[i1]

        let p0 = v0.position
        let c1 = NormalizedPoint(x: p0.x + v0.outTangent.x, y: p0.y + v0.outTangent.y)
        let p3 = v1.position
        let c2 = NormalizedPoint(x: p3.x + v1.inTangent.x, y: p3.y + v1.inTangent.y)

        // De Casteljau split at u
        let m0 = lerpPt(p0, c1, u)
        let m1 = lerpPt(c1, c2, u)
        let m2 = lerpPt(c2, p3, u)
        let q0 = lerpPt(m0, m1, u)
        let q1 = lerpPt(m1, m2, u)
        let mid = lerpPt(q0, q1, u)

        snapshot.vertices[i0].outTangent = Vector2D(x: m0.x - p0.x, y: m0.y - p0.y)
        snapshot.vertices[i1].inTangent = Vector2D(x: m2.x - p3.x, y: m2.y - p3.y)

        let inserted = BezierMaskVertex(
            position: mid,
            inTangent: Vector2D(x: q0.x - mid.x, y: q0.y - mid.y),
            outTangent: Vector2D(x: q1.x - mid.x, y: q1.y - mid.y)
        )
        snapshot.vertices.insert(inserted, at: i0 + 1)
        selectedVertexIndex = i0 + 1
    }

    public mutating func moveVertex(index: Int, to position: NormalizedPoint) {
        guard snapshot.vertices.indices.contains(index) else { return }
        snapshot.vertices[index].position = position
        selectedVertexIndex = index
    }

    public mutating func moveOutTangent(
        index: Int,
        to tangent: Vector2D,
        mirrorOpposite: Bool = true
    ) {
        guard snapshot.vertices.indices.contains(index) else { return }
        snapshot.vertices[index].outTangent = tangent
        if mirrorOpposite {
            snapshot.vertices[index].inTangent = Vector2D(x: -tangent.x, y: -tangent.y)
        }
    }

    public mutating func moveInTangent(
        index: Int,
        to tangent: Vector2D,
        mirrorOpposite: Bool = true
    ) {
        guard snapshot.vertices.indices.contains(index) else { return }
        snapshot.vertices[index].inTangent = tangent
        if mirrorOpposite {
            snapshot.vertices[index].outTangent = Vector2D(x: -tangent.x, y: -tangent.y)
        }
    }

    public mutating func deleteVertex(at index: Int) {
        guard snapshot.vertices.indices.contains(index) else { return }
        snapshot.vertices.remove(at: index)
        if snapshot.vertices.isEmpty {
            selectedVertexIndex = nil
        } else {
            selectedVertexIndex = min(index, snapshot.vertices.count - 1)
        }
    }

    public mutating func toggleClosed() {
        snapshot.isClosed.toggle()
    }

    public func commitKeyframe(
        into config: inout BezierPenMaskConfig,
        at time: MediaTime,
        easingOut: EasingKind = .linear
    ) {
        config.path.upsertKeyframe(
            Keyframe(time: time, value: snapshot, easingOut: easingOut)
        )
    }

    private func lerpPt(_ a: NormalizedPoint, _ b: NormalizedPoint, _ t: Double) -> NormalizedPoint {
        NormalizedPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

/// CoreGraphics grayscale rasterizer producing `.r8Unorm` masks from any `BezierPenPathSnapshot`.
public final class BezierMaskRasterizer: @unchecked Sendable {
    public let device: any MTLDevice

    public init(device: any MTLDevice) {
        self.device = device
    }

    public func rasterize(
        snapshot: BezierPenPathSnapshot,
        width: Int,
        height: Int
    ) throws -> any MTLTexture {
        let w = max(2, width)
        let h = max(2, height)

        var pixels = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            throw OpenStarVisionError.rasterizationFailed("Unable to allocate \(w)x\(h) grayscale CGContext.")
        }

        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.setFillColor(gray: 1.0, alpha: 1.0)
        ctx.setStrokeColor(gray: 1.0, alpha: 1.0)

        let path = BezierPenPathEngine.buildCGPath(
            from: snapshot,
            pixelSize: PixelSize(width: w, height: h),
            flipYForBitmapCGContext: true
        )
        ctx.addPath(path)
        if snapshot.isClosed && snapshot.vertices.count >= 3 {
            ctx.fillPath(using: .winding)
        } else if snapshot.vertices.count >= 2 {
            ctx.setLineWidth(max(2.0, Double(min(w, h)) * 0.01))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw OpenStarVisionError.rasterizationFailed("Unable to allocate .r8Unorm MTLTexture (\(w)x\(h)).")
        }
        tex.replace(
            region: MTLRegionMake2D(0, 0, w, h),
            mipmapLevel: 0,
            withBytes: pixels,
            bytesPerRow: w
        )
        return tex
    }
}
