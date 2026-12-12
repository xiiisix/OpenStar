import Foundation
import simd

/// 16-byte aligned 3D vertex matching `Vertex3D` in `OpenStar3DShaders.metal`.
public struct Vertex3D: Sendable, Equatable {
    public var position: SIMD4<Float>
    public var normal: SIMD4<Float>
    public var uvColor: SIMD4<Float>

    public init(
        position: SIMD4<Float>,
        normal: SIMD4<Float>,
        uv: SIMD2<Float>,
        facetID: Float = 0
    ) {
        self.position = position
        self.normal = normal
        self.uvColor = SIMD4<Float>(uv.x, uv.y, facetID, 1.0)
    }
}

/// 16-byte aligned 3D uniform buffer matching `Uniforms3D` in `OpenStar3DShaders.metal`.
public struct Uniforms3D: Sendable {
    public var modelMatrix: simd_float4x4
    public var viewProjectionMatrix: simd_float4x4
    public var normalMatrix: simd_float4x4
    public var cameraPosition: SIMD4<Float>
    public var lightDirection: SIMD4<Float>
    public var baseTint: SIMD4<Float>
    public var rimColor: SIMD4<Float>
    public var materialParams: SIMD4<Float>

    public init(
        modelMatrix: simd_float4x4,
        viewProjectionMatrix: simd_float4x4,
        normalMatrix: simd_float4x4,
        cameraPosition: SIMD4<Float>,
        lightDirection: SIMD4<Float>,
        baseTint: SIMD4<Float>,
        rimColor: SIMD4<Float>,
        materialParams: SIMD4<Float>
    ) {
        self.modelMatrix = modelMatrix
        self.viewProjectionMatrix = viewProjectionMatrix
        self.normalMatrix = normalMatrix
        self.cameraPosition = cameraPosition
        self.lightDirection = lightDirection
        self.baseTint = baseTint
        self.rimColor = rimColor
        self.materialParams = materialParams
    }
}

/// Shading mode for Video Star–style 3D objects.
public enum RenderMode3D: Int, CaseIterable, Codable, Sendable {
    case textured = 0
    case hologram = 1
    case wireframe = 2
    case chrome = 3

    public var displayName: String {
        switch self {
        case .textured: return "Video Textured"
        case .hologram: return "Hologram"
        case .wireframe: return "Neon Wireframe"
        case .chrome: return "Y2K Chrome"
        }
    }
}

/// All 24 built-in Video Star 3D shapes & surfaces.
public enum Mesh3DShape: String, CaseIterable, Codable, Sendable, Identifiable {
    case cube
    case roundedCube
    case sphere
    case hemisphere
    case pyramid
    case octahedron
    case icosahedron
    case dodecahedron
    case cylinder
    case cone
    case torus
    case star3D
    case heart3D
    case diamond
    case prism
    case phoneScreen
    case filmStrip
    case carouselRing
    case tunnel3D
    case wavePlane
    case pageCurl
    case shatterGrid
    case crystalShard
    case ribbonHelix

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cube: return "3D Cube"
        case .roundedCube: return "Beveled Cube"
        case .sphere: return "3D Sphere"
        case .hemisphere: return "Dome Hemisphere"
        case .pyramid: return "Pyramid"
        case .octahedron: return "Octahedron"
        case .icosahedron: return "Icosahedron"
        case .dodecahedron: return "Poly Crystal"
        case .cylinder: return "3D Cylinder"
        case .cone: return "3D Cone"
        case .torus: return "3D Donut / Torus"
        case .star3D: return "3D Star"
        case .heart3D: return "3D Heart"
        case .diamond: return "3D Diamond"
        case .prism: return "Triangular Prism"
        case .phoneScreen: return "3D iPhone Frame"
        case .filmStrip: return "Curved Film Strip"
        case .carouselRing: return "3D Carousel Ring"
        case .tunnel3D: return "3D Infinite Tunnel"
        case .wavePlane: return "3D Wave Flag"
        case .pageCurl: return "3D Page Curl"
        case .shatterGrid: return "3D Shatter Tiles"
        case .crystalShard: return "Crystal Shard"
        case .ribbonHelix: return "3D Spiral Ribbon"
        }
    }

    public var category: String {
        switch self {
        case .cube, .roundedCube, .sphere, .hemisphere, .pyramid, .cylinder, .cone, .torus:
            return "Primitives"
        case .octahedron, .icosahedron, .dodecahedron, .diamond, .prism, .crystalShard:
            return "Crystals & Geo"
        case .star3D, .heart3D, .phoneScreen, .filmStrip:
            return "Video Star Props"
        case .carouselRing, .tunnel3D, .wavePlane, .pageCurl, .shatterGrid, .ribbonHelix:
            return "3D Deformers"
        }
    }
}

/// CPU-side 3D triangle mesh (positions, normals, UVs, and 32-bit indices).
public struct Mesh3D: Sendable {
    public let name: String
    public let vertices: [Vertex3D]
    public let indices: [UInt32]

    public init(name: String, vertices: [Vertex3D], indices: [UInt32]) {
        self.name = name
        self.vertices = vertices
        self.indices = indices
    }

    public var triangleCount: Int { indices.count / 3 }
}

/// 3D object transform (position, Euler XYZ radians, scale).
public struct Transform3D: Codable, Sendable, Equatable {
    public var positionX: Float
    public var positionY: Float
    public var positionZ: Float
    public var rotationX: Float
    public var rotationY: Float
    public var rotationZ: Float
    public var scaleX: Float
    public var scaleY: Float
    public var scaleZ: Float

    public init(
        positionX: Float = 0,
        positionY: Float = 0,
        positionZ: Float = 0,
        rotationX: Float = 0.25,
        rotationY: Float = 0.45,
        rotationZ: Float = 0,
        scaleX: Float = 1,
        scaleY: Float = 1,
        scaleZ: Float = 1
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.positionZ = positionZ
        self.rotationX = rotationX
        self.rotationY = rotationY
        self.rotationZ = rotationZ
        self.scaleX = scaleX
        self.scaleY = scaleY
        self.scaleZ = scaleZ
    }

    public var modelMatrix: simd_float4x4 {
        let t = Matrix4x4Math.translation(positionX, positionY, positionZ)
        let rx = Matrix4x4Math.rotationX(rotationX)
        let ry = Matrix4x4Math.rotationY(rotationY)
        let rz = Matrix4x4Math.rotationZ(rotationZ)
        let s = Matrix4x4Math.scale(scaleX, scaleY, scaleZ)
        return t * ry * rx * rz * s
    }
}

/// 3D perspective camera parameters.
public struct Camera3D: Codable, Sendable, Equatable {
    public var distance: Float
    public var fovDegrees: Float
    public var orbitYaw: Float
    public var orbitPitch: Float
    public var nearZ: Float
    public var farZ: Float

    public init(
        distance: Float = 3.2,
        fovDegrees: Float = 45.0,
        orbitYaw: Float = 0,
        orbitPitch: Float = 0,
        nearZ: Float = 0.1,
        farZ: Float = 100.0
    ) {
        self.distance = distance
        self.fovDegrees = fovDegrees
        self.orbitYaw = orbitYaw
        self.orbitPitch = orbitPitch
        self.nearZ = nearZ
        self.farZ = farZ
    }

    public var eyePosition: SIMD4<Float> {
        let cp = cos(orbitPitch)
        let x = distance * cp * sin(orbitYaw)
        let y = distance * sin(orbitPitch)
        let z = distance * cp * cos(orbitYaw)
        return SIMD4<Float>(x, y, z, 1.0)
    }

    public func viewProjectionMatrix(aspectRatio: Float) -> simd_float4x4 {
        let eye = eyePosition
        let view = Matrix4x4Math.lookAt(
            eye: SIMD3<Float>(eye.x, eye.y, eye.z),
            center: SIMD3<Float>(0, 0, 0),
            up: SIMD3<Float>(0, 1, 0)
        )
        let proj = Matrix4x4Math.perspective(
            fovRadians: fovDegrees * (.pi / 180.0),
            aspect: max(aspectRatio, 0.1),
            nearZ: nearZ,
            farZ: farZ
        )
        return proj * view
    }
}

/// Material & studio lighting parameters for 3D rendering.
public struct Material3D: Codable, Sendable, Equatable {
    public var mode: RenderMode3D
    public var shininess: Float
    public var metallic: Float
    public var ambient: Float
    public var rimStrength: Float
    public var rimR: Float
    public var rimG: Float
    public var rimB: Float

    public init(
        mode: RenderMode3D = .textured,
        shininess: Float = 42.0,
        metallic: Float = 0.35,
        ambient: Float = 0.36,
        rimStrength: Float = 0.55,
        rimR: Float = 0.45,
        rimG: Float = 0.78,
        rimB: Float = 1.0
    ) {
        self.mode = mode
        self.shininess = shininess
        self.metallic = metallic
        self.ambient = ambient
        self.rimStrength = rimStrength
        self.rimR = rimR
        self.rimG = rimG
        self.rimB = rimB
    }
}

/// Right-handed Metal NDC (z in [0, 1]) 4x4 matrix math helpers.
public enum Matrix4x4Math: Sendable {
    public static func translation(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(x, y, z, 1)
        )
    }

    public static func scale(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
        simd_float4x4(
            SIMD4<Float>(x, 0, 0, 0),
            SIMD4<Float>(0, y, 0, 0),
            SIMD4<Float>(0, 0, z, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    public static func rotationX(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(1, 0, 0, 0),
            SIMD4<Float>(0, c, s, 0),
            SIMD4<Float>(0, -s, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    public static func rotationY(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(c, 0, -s, 0),
            SIMD4<Float>(0, 1, 0, 0),
            SIMD4<Float>(s, 0, c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    public static func rotationZ(_ a: Float) -> simd_float4x4 {
        let c = cos(a), s = sin(a)
        return simd_float4x4(
            SIMD4<Float>(c, s, 0, 0),
            SIMD4<Float>(-s, c, 0, 0),
            SIMD4<Float>(0, 0, 1, 0),
            SIMD4<Float>(0, 0, 0, 1)
        )
    }

    public static func perspective(fovRadians: Float, aspect: Float, nearZ: Float, farZ: Float) -> simd_float4x4 {
        let ys = 1.0 / tan(fovRadians * 0.5)
        let xs = ys / aspect
        let zs = farZ / (nearZ - farZ)
        return simd_float4x4(
            SIMD4<Float>(xs, 0, 0, 0),
            SIMD4<Float>(0, ys, 0, 0),
            SIMD4<Float>(0, 0, zs, -1),
            SIMD4<Float>(0, 0, zs * nearZ, 0)
        )
    }

    public static func lookAt(eye: SIMD3<Float>, center: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let z = simd_normalize(eye - center)
        let x = simd_normalize(simd_cross(up, z))
        let y = simd_cross(z, x)
        return simd_float4x4(
            SIMD4<Float>(x.x, y.x, z.x, 0),
            SIMD4<Float>(x.y, y.y, z.y, 0),
            SIMD4<Float>(x.z, y.z, z.z, 0),
            SIMD4<Float>(-simd_dot(x, eye), -simd_dot(y, eye), -simd_dot(z, eye), 1)
        )
    }
}

/// Ready-to-use Video Star 3D preset pairing a 3D shape, material, camera, and animated transform.
public struct Scene3DPreset: Codable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let shape: Mesh3DShape
    public let material: Material3D
    public let camera: Camera3D
    public let baseTransform: Transform3D
    public let spinSpeedY: Float
    public let spinSpeedX: Float

    public init(
        id: String,
        name: String,
        shape: Mesh3DShape,
        material: Material3D = Material3D(),
        camera: Camera3D = Camera3D(),
        baseTransform: Transform3D = Transform3D(),
        spinSpeedY: Float = 1.2,
        spinSpeedX: Float = 0.25
    ) {
        self.id = id
        self.name = name
        self.shape = shape
        self.material = material
        self.camera = camera
        self.baseTransform = baseTransform
        self.spinSpeedY = spinSpeedY
        self.spinSpeedX = spinSpeedX
    }

    public func transform(at timeSeconds: Float) -> Transform3D {
        var t = baseTransform
        t.rotationY += spinSpeedY * timeSeconds
        t.rotationX += spinSpeedX * timeSeconds
        return t
    }
}

/// 24 curated Video Star–style 3D presets.
public enum Scene3DPresetLibrary: Sendable {
    public static let allPresets: [Scene3DPreset] = Mesh3DShape.allCases.enumerated().map { idx, shape in
        let mode: RenderMode3D
        switch idx % 4 {
        case 0: mode = .textured
        case 1: mode = .chrome
        case 2: mode = .hologram
        default: mode = .wireframe
        }
        return Scene3DPreset(
            id: "3d.\(shape.rawValue)",
            name: "\(shape.displayName) Spin",
            shape: shape,
            material: Material3D(mode: idx < 12 ? .textured : mode),
            camera: Camera3D(distance: shape == .tunnel3D ? 2.1 : 3.1, fovDegrees: 46),
            baseTransform: Transform3D(rotationX: 0.22, rotationY: 0.48, rotationZ: 0.0),
            spinSpeedY: 1.35,
            spinSpeedX: 0.28
        )
    }

    public static func preset(id: String) -> Scene3DPreset? {
        allPresets.first { $0.id == id }
    }
}
