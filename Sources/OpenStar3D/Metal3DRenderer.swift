import CoreGraphics
import Foundation
import Metal
import UIKit
import simd
import OpenStarMetal

public enum OpenStar3DError: Error, Sendable {
    case shaderLibraryUnavailable(String)
    case pipelineCreationFailed(String)
    case textureCreationFailed
    case encodingFailed
}

/// Real-time Metal GPU 3D renderer supporting depth buffering, studio Blinn-Phong/Chrome/Hologram
/// shading, and live video-texture wrapping onto all 24 Video Star 3D shapes or `.obj` meshes.
public final class Metal3DRenderer: @unchecked Sendable {
    public let deviceContext: MetalDeviceContext
    private let pipelineState: any MTLRenderPipelineState
    private let depthStencilState: any MTLDepthStencilState
    private let lock = NSLock()
    private var defaultAlbedoTexture: (any MTLTexture)?

    public init(deviceContext: MetalDeviceContext) throws {
        self.deviceContext = deviceContext
        let device = deviceContext.device

        guard let library = try? device.makeDefaultLibrary(bundle: Bundle.module) else {
            throw OpenStar3DError.shaderLibraryUnavailable("Failed to load OpenStar3D Metal library.")
        }
        guard let vertexFn = library.makeFunction(name: "openstar3d_vertex"),
              let fragmentFn = library.makeFunction(name: "openstar3d_fragment") else {
            throw OpenStar3DError.shaderLibraryUnavailable("Missing openstar3d_vertex or openstar3d_fragment.")
        }

        let pDesc = MTLRenderPipelineDescriptor()
        pDesc.label = "OpenStar3DPipeline"
        pDesc.vertexFunction = vertexFn
        pDesc.fragmentFunction = fragmentFn
        pDesc.colorAttachments[0].pixelFormat = .rgba8Unorm
        pDesc.colorAttachments[0].isBlendingEnabled = true
        pDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        pDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        pDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
        pDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pDesc.depthAttachmentPixelFormat = .depth32Float

        do {
            self.pipelineState = try device.makeRenderPipelineState(descriptor: pDesc)
        } catch {
            throw OpenStar3DError.pipelineCreationFailed(error.localizedDescription)
        }

        let dsDesc = MTLDepthStencilDescriptor()
        dsDesc.depthCompareFunction = .lessEqual
        dsDesc.isDepthWriteEnabled = true
        guard let ds = device.makeDepthStencilState(descriptor: dsDesc) else {
            throw OpenStar3DError.pipelineCreationFailed("Failed to create depth stencil state.")
        }
        self.depthStencilState = ds
    }

    /// Renders a 3D mesh (with optional live video/image texture) to a transparent RGBA8Unorm Metal texture.
    public func renderToTexture(
        mesh: Mesh3D,
        albedoTexture: (any MTLTexture)? = nil,
        transform: Transform3D = Transform3D(),
        camera: Camera3D = Camera3D(),
        material: Material3D = Material3D(),
        width: Int = 512,
        height: Int = 512,
        timeSeconds: Float = 0
    ) throws -> any MTLTexture {
        let device = deviceContext.device
        let w = max(width, 16)
        let h = max(height, 16)

        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        colorDesc.usage = [.renderTarget, .shaderRead]
        colorDesc.storageMode = .shared
        guard let colorTex = device.makeTexture(descriptor: colorDesc) else {
            throw OpenStar3DError.textureCreationFailed
        }

        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        depthDesc.usage = .renderTarget
        depthDesc.storageMode = .private
        guard let depthTex = device.makeTexture(descriptor: depthDesc) else {
            throw OpenStar3DError.textureCreationFailed
        }

        guard let vBuf = device.makeBuffer(
            bytes: mesh.vertices,
            length: MemoryLayout<Vertex3D>.stride * mesh.vertices.count,
            options: .storageModeShared
        ),
        let iBuf = device.makeBuffer(
            bytes: mesh.indices,
            length: MemoryLayout<UInt32>.stride * mesh.indices.count,
            options: .storageModeShared
        ) else {
            throw OpenStar3DError.encodingFailed
        }

        let model = transform.modelMatrix
        let vp = camera.viewProjectionMatrix(aspectRatio: Float(w) / Float(h))
        let normalMat = model.inverse.transpose
        let eye = camera.eyePosition
        let light = simd_normalize(SIMD3<Float>(0.55, 0.72, 0.88))

        var uniforms = Uniforms3D(
            modelMatrix: model,
            viewProjectionMatrix: vp,
            normalMatrix: normalMat,
            cameraPosition: SIMD4<Float>(eye.x, eye.y, eye.z, timeSeconds),
            lightDirection: SIMD4<Float>(light.x, light.y, light.z, 0.92),
            baseTint: SIMD4<Float>(1, 1, 1, 1),
            rimColor: SIMD4<Float>(material.rimR, material.rimG, material.rimB, material.rimStrength),
            materialParams: SIMD4<Float>(material.shininess, material.metallic, material.ambient, Float(material.mode.rawValue))
        )

        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = colorTex
        passDesc.colorAttachments[0].loadAction = .clear
        passDesc.colorAttachments[0].storeAction = .store
        passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        passDesc.depthAttachment.texture = depthTex
        passDesc.depthAttachment.loadAction = .clear
        passDesc.depthAttachment.storeAction = .dontCare
        passDesc.depthAttachment.clearDepth = 1.0

        let boundAlbedo = try albedoTexture ?? fallbackGradientTexture()

        guard let cmdBuf = deviceContext.commandQueue.makeCommandBuffer(),
              let enc = cmdBuf.makeRenderCommandEncoder(descriptor: passDesc) else {
            throw OpenStar3DError.encodingFailed
        }

        enc.setRenderPipelineState(pipelineState)
        enc.setDepthStencilState(depthStencilState)
        enc.setCullMode(.none)
        enc.setVertexBuffer(vBuf, offset: 0, index: 0)
        enc.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms3D>.stride, index: 1)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms3D>.stride, index: 0)
        enc.setFragmentTexture(boundAlbedo, index: 0)
        enc.drawIndexedPrimitives(
            type: .triangle,
            indexCount: mesh.indices.count,
            indexType: .uint32,
            indexBuffer: iBuf,
            indexBufferOffset: 0
        )
        enc.endEncoding()
        cmdBuf.commit()
        cmdBuf.waitUntilCompleted()

        return colorTex
    }

    /// Renders a 3D shape textured with optional input image data into a transparent PNG `Data`.
    public func renderShapeToPNG(
        shape: Mesh3DShape,
        sourceImageData: Data? = nil,
        transform: Transform3D = Transform3D(),
        camera: Camera3D = Camera3D(),
        material: Material3D = Material3D(),
        width: Int = 512,
        height: Int = 512,
        timeSeconds: Float = 0
    ) throws -> Data {
        let mesh = MeshGenerator3D.makeMesh(for: shape, timeSeconds: timeSeconds)
        let albedo = sourceImageData.flatMap { try? makeTexture(from: $0) }
        let outTex = try renderToTexture(
            mesh: mesh,
            albedoTexture: albedo,
            transform: transform,
            camera: camera,
            material: material,
            width: width,
            height: height,
            timeSeconds: timeSeconds
        )
        return try encodePNG(from: outTex)
    }

    private func fallbackGradientTexture() throws -> any MTLTexture {
        lock.lock()
        if let existing = defaultAlbedoTexture {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let size = 128
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let u = Float(x) / Float(size - 1)
                let v = Float(y) / Float(size - 1)
                let idx = (y * size + x) * 4
                pixels[idx] = UInt8(clamp01(0.18 + 0.78 * u) * 255)
                pixels[idx + 1] = UInt8(clamp01(0.26 + 0.58 * (1.0 - v)) * 255)
                pixels[idx + 2] = UInt8(clamp01(0.65 + 0.35 * v) * 255)
                pixels[idx + 3] = 255
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size, height: size, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let tex = deviceContext.device.makeTexture(descriptor: desc) else {
            throw OpenStar3DError.textureCreationFailed
        }
        tex.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: pixels, bytesPerRow: size * 4)

        lock.lock()
        defaultAlbedoTexture = tex
        lock.unlock()
        return tex
    }

    private func makeTexture(from imageData: Data) throws -> any MTLTexture {
        guard let uiImage = UIImage(data: imageData), let cgImage = uiImage.cgImage else {
            throw OpenStar3DError.textureCreationFailed
        }
        let w = cgImage.width
        let h = cgImage.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw OpenStar3DError.textureCreationFailed
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let tex = deviceContext.device.makeTexture(descriptor: desc) else {
            throw OpenStar3DError.textureCreationFailed
        }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: rgba, bytesPerRow: w * 4)
        return tex
    }

    private func encodePNG(from texture: any MTLTexture) throws -> Data {
        let w = texture.width
        let h = texture.height
        let bpr = w * 4
        var bytes = [UInt8](repeating: 0, count: bpr * h)
        texture.getBytes(&bytes, bytesPerRow: bpr, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(
                width: w,
                height: h,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bpr,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ),
              let png = UIImage(cgImage: cg).pngData() else {
            throw OpenStar3DError.encodingFailed
        }
        return png
    }

    private func clamp01(_ v: Float) -> Float {
        min(max(v, 0), 1)
    }
}
