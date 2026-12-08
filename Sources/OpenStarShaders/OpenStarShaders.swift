import Foundation
import Metal
import simd
import OpenStarCore
import OpenStarMetal

public enum OpenStarShaderError: Error, Sendable, LocalizedError {
    case shaderLibraryLoadFailed(String)
    case shaderFunctionNotFound(String)
    case pipelineCreationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .shaderLibraryLoadFailed(let reason):
            return "Failed to load OpenStarShaders Metal library: \(reason)"
        case .shaderFunctionNotFound(let name):
            return "Shader entrypoint '\(name)' was not found in OpenStarShaders library."
        case .pipelineCreationFailed(let reason):
            return "Failed to build Metal pipeline state: \(reason)"
        }
    }
}

/// Loads compiled `default.metallib` in Xcode iOS builds or compiles all `.h`/`.metal`
/// shader sources directly from `Bundle.module`.
public enum EffectShaderLibraryLoader {
    private static let shaderResources: [(name: String, ext: String)] = [
        ("OpenStarShadersTypes", "h"),
        ("OpenStarShadersTypesPart2", "h"),
        ("OpenStarShadersTypesPart3", "h"),
        ("MotionTileShakeShaders", "metal"),
        ("GeometryAndTemporalShaders", "metal"),
        ("WarpsAndOpticalShaders", "metal"),
        ("GlowLightColorShaders", "metal"),
        ("GlitchRetroStylizeShaders", "metal"),
        ("ArtAndAtmosphereShaders", "metal")
    ]

    public static func loadLibrary(for device: any MTLDevice) throws -> any MTLLibrary {
        if let precompiled = try? device.makeDefaultLibrary(bundle: Bundle.module) {
            return precompiled
        }

        var combinedSource = ""
        for item in shaderResources {
            guard let url = resolveResourceURL(name: item.name, ext: item.ext) else {
                throw OpenStarShaderError.shaderLibraryLoadFailed(
                    "Missing shader file '\(item.name).\(item.ext)' in Bundle.module."
                )
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            let stripped = text
                .replacingOccurrences(of: "#include \"OpenStarShadersTypes.h\"", with: "")
                .replacingOccurrences(of: "#include \"OpenStarShadersTypesPart2.h\"", with: "")
                .replacingOccurrences(of: "#include \"OpenStarShadersTypesPart3.h\"", with: "")
            combinedSource += "\n// === \(item.name).\(item.ext) ===\n" + stripped + "\n"
        }

        let options = MTLCompileOptions()
        options.fastMathEnabled = true
        do {
            return try device.makeLibrary(source: combinedSource, options: options)
        } catch {
            throw OpenStarShaderError.shaderLibraryLoadFailed(error.localizedDescription)
        }
    }

    private static func resolveResourceURL(name: String, ext: String) -> URL? {
        if let direct = Bundle.module.url(forResource: name, withExtension: ext) {
            return direct
        }
        return Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Shaders")
    }
}

private struct ShaderTextureReleaseBox: @unchecked Sendable {
    let textures: [any MTLTexture]
}

/// Thread-safe scratch texture pool for multi-pass Dual-Kawase bloom & Sobel edge pyramids.
private final class KawasePyramidScratchPool: @unchecked Sendable {
    private struct Key: Hashable {
        let width: Int
        let height: Int
        let pixelFormat: MTLPixelFormat
    }

    private let lock = NSLock()
    private var available: [Key: [any MTLTexture]] = [:]

    func acquire(
        device: any MTLDevice,
        width: Int,
        height: Int,
        pixelFormat: MTLPixelFormat
    ) throws -> any MTLTexture {
        let w = max(1, width)
        let h = max(1, height)
        let key = Key(width: w, height: h, pixelFormat: pixelFormat)

        lock.lock()
        if var bucket = available[key], let reused = bucket.popLast() {
            available[key] = bucket
            lock.unlock()
            return reused
        }
        lock.unlock()

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: w,
            height: h,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        guard let texture = device.makeTexture(descriptor: desc) else {
            throw OpenStarMetalError.textureCreationFailed(width: w, height: h)
        }
        return texture
    }

    func release(_ textures: [any MTLTexture]) {
        guard !textures.isEmpty else { return }
        lock.lock()
        for tex in textures {
            let key = Key(width: tex.width, height: tex.height, pixelFormat: tex.pixelFormat)
            var bucket = available[key, default: []]
            if bucket.count < 12 {
                bucket.append(tex)
                available[key] = bucket
            }
        }
        lock.unlock()
    }
}

/// Complete GPU effect renderer implementing `EffectRenderHook` for all 39 Video Star-parity
/// effects (#1–#39), Dual-Kawase blur pyramids, `.cube` 3D LUTs, and compute sparkle glints.
public final class OpenStarEffectPipeline: EffectRenderHook, @unchecked Sendable {
    public static let part1EffectIDs: [EffectIdentifier] = [
        .motionTile,
        .cameraShake,
        .twitchJitter,
        .directionalRadialBlur,
        .spinSwirlTransition,
        .cube3D,
        .flipPageCurl3D,
        .splitScreenGrid,
        .echoGhostTrail,
        .slitScanTimeDisplacement,
        .waveWarp,
        .ripple,
        .turbulentDisplace,
        .pinchBulgeTwirl,
        .fisheyeLens,
        .perspectiveCornerPin,
        .liquifyMesh,
        .mirrorKaleidoscope,
        .spherizeCylinderWrap
    ]

    public static let part2EffectIDs: [EffectIdentifier] = [
        .dualKawaseGlow,
        .volumetricLightRays,
        .lensFlareAnamorphic,
        .rgbSplitChromatic,
        .prismSpectral,
        .beatFlashStrobe,
        .colorGradingSuite,
        .colorizeDuotoneTritone,
        .selectiveColorIsolation,
        .invertSolarizePosterize,
        .lut3DImporter,
        .vhsAnalogTape,
        .crtMonitor,
        .digitalGlitchDatamosh,
        .pixelateMosaicHex,
        .halftoneComicCrosshatch,
        .neonEdgeDetect,
        .filmGrainDust,
        .vignetteBorder,
        .sparkleGlitterStarburst
    ]

    public static let part3EffectIDs: [EffectIdentifier] = [
        .kuwaharaOilPaint,
        .thermalInfrared,
        .pencilSketchCharcoal,
        .embossMetallicRelief,
        .tiltShiftMiniature,
        .bokehBlur,
        .kaleidoTunnel,
        .laserScanSweep,
        .rainGlassCondensation,
        .cartoonCelShader,
        .ghostColorEcho
    ]

    public static let allEffectIDs: [EffectIdentifier] = part1EffectIDs + part2EffectIDs + part3EffectIDs

    public let deviceContext: MetalDeviceContext
    public let library: any MTLLibrary
    public let evaluator: EffectParameterEvaluator
    public let temporalHistory: TemporalFrameHistoryRing
    public let lutCache: CubeLUTCache

    private let fragmentPipelines: [EffectIdentifier: any MTLRenderPipelineState]
    private let glowPrefilterPipeline: any MTLRenderPipelineState
    private let kawaseDownsamplePipeline: any MTLRenderPipelineState
    private let kawaseUpsamplePipeline: any MTLRenderPipelineState
    private let sobelEdgePrefilterPipeline: any MTLRenderPipelineState
    private let sparkleComputePipeline: any MTLComputePipelineState
    private let pyramidPool = KawasePyramidScratchPool()

    public var supportedEffects: Set<EffectIdentifier> {
        var set = Set(fragmentPipelines.keys)
        set.insert(.sparkleGlitterStarburst)
        return set
    }

    public init(
        deviceContext: MetalDeviceContext,
        evaluator: EffectParameterEvaluator = EffectParameterEvaluator()
    ) throws {
        let lib = try EffectShaderLibraryLoader.loadLibrary(for: deviceContext.device)
        guard let vertexFn = lib.makeFunction(name: "openstar_fxFullscreenVertex") else {
            throw OpenStarShaderError.shaderFunctionNotFound("openstar_fxFullscreenVertex")
        }

        func makeFrag(_ name: String) throws -> any MTLRenderPipelineState {
            guard let fn = lib.makeFunction(name: name) else {
                throw OpenStarShaderError.shaderFunctionNotFound(name)
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFn
            desc.fragmentFunction = fn
            desc.colorAttachments[0].pixelFormat = deviceContext.colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = false
            do {
                return try deviceContext.device.makeRenderPipelineState(descriptor: desc)
            } catch {
                throw OpenStarShaderError.pipelineCreationFailed("\(name): \(error.localizedDescription)")
            }
        }

        var compiledFragments: [EffectIdentifier: any MTLRenderPipelineState] = [:]
        for effectID in Self.allEffectIDs where effectID != .sparkleGlitterStarburst {
            let descriptor = EffectCatalog.descriptor(for: effectID)
            compiledFragments[effectID] = try makeFrag(descriptor.shaderFunctionName)
        }

        guard let sparkleKernelFn = lib.makeFunction(name: "openstar_sparkleGlitter") else {
            throw OpenStarShaderError.shaderFunctionNotFound("openstar_sparkleGlitter")
        }
        let sparklePipe: any MTLComputePipelineState
        do {
            sparklePipe = try deviceContext.device.makeComputePipelineState(function: sparkleKernelFn)
        } catch {
            throw OpenStarShaderError.pipelineCreationFailed("openstar_sparkleGlitter: \(error.localizedDescription)")
        }

        self.deviceContext = deviceContext
        self.library = lib
        self.evaluator = evaluator
        self.temporalHistory = TemporalFrameHistoryRing(device: deviceContext.device)
        self.lutCache = CubeLUTCache(device: deviceContext.device)
        self.fragmentPipelines = compiledFragments
        self.glowPrefilterPipeline = try makeFrag("openstar_glowPrefilter")
        self.kawaseDownsamplePipeline = try makeFrag("openstar_kawaseDownsample")
        self.kawaseUpsamplePipeline = try makeFrag("openstar_kawaseUpsample")
        self.sobelEdgePrefilterPipeline = try makeFrag("openstar_sobelEdgePrefilter")
        self.sparkleComputePipeline = sparklePipe
    }

    public func apply(
        effect: EffectInstance,
        input: any MTLTexture,
        output: any MTLTexture,
        time: MediaTime,
        commandBuffer: any MTLCommandBuffer,
        auxiliaryTextures: [String: any MTLTexture]
    ) throws {
        guard effect.isEnabled else {
            try blitCopy(from: input, to: output, commandBuffer: commandBuffer)
            return
        }

        let aspect = Float(max(1, output.width)) / Float(max(1, output.height))
        let mixAmount = evaluator.evaluateMix(effect, at: time)
        let timeSec = Float(time.seconds)

        // Handle #39 Compute Shader separately
        if effect.effectID == .sparkleGlitterStarburst {
            try encodeSparkleCompute(
                effect: effect,
                input: input,
                output: output,
                time: time,
                aspect: aspect,
                mixAmount: mixAmount,
                commandBuffer: commandBuffer
            )
            return
        }

        guard let pipeline = fragmentPipelines[effect.effectID] else {
            try blitCopy(from: input, to: output, commandBuffer: commandBuffer)
            return
        }

        // Temporal effects must push current frame BEFORE opening MTLRenderCommandEncoder
        var temporalState: TemporalRingState?
        if effect.effectID == .splitScreenGrid ||
            effect.effectID == .echoGhostTrail ||
            effect.effectID == .slitScanTimeDisplacement ||
            effect.effectID == .digitalGlitchDatamosh {
            temporalState = try temporalHistory.pushFrame(input, for: effect.id, commandBuffer: commandBuffer)
        }

        // Prepare pre-render auxiliary textures BEFORE main render pass encoder
        var liquifyTex: (any MTLTexture)?
        if effect.effectID == .liquifyMesh {
            let mesh = effect.liquifyMesh ?? LiquifyMeshDisplacement()
            liquifyTex = try LiquifyMeshController.makeDisplacementTexture(
                from: mesh,
                device: deviceContext.device
            )
        }

        var glowResultTex: (any MTLTexture)?
        var sobelEdgeTex: (any MTLTexture)?
        var sobelNeonUniforms = NeonEdgeDetectUniforms()

        if effect.effectID == .dualKawaseGlow {
            let threshold = evaluator.float("threshold", in: effect, at: time)
            let radius = evaluator.float("radius", in: effect, at: time)
            glowResultTex = try encodeGlowPyramid(
                input: input,
                threshold: threshold,
                radius: radius,
                commandBuffer: commandBuffer
            )
        } else if effect.effectID == .neonEdgeDetect {
            let edgeThreshold = evaluator.float("edgeThreshold", in: effect, at: time)
            let glowRadius = evaluator.float("glowRadius", in: effect, at: time)
            let neonColor = evaluator.color("neonColor", in: effect, at: time).simd4
            let bgOpacity = evaluator.float("bgOpacity", in: effect, at: time)

            sobelNeonUniforms.neonColor = neonColor
            sobelNeonUniforms.texelSize = SIMD2<Float>(
                1.0 / Float(max(1, input.width)),
                1.0 / Float(max(1, input.height))
            )
            sobelNeonUniforms.edgeThreshold = edgeThreshold
            sobelNeonUniforms.glowRadius = glowRadius
            sobelNeonUniforms.bgOpacity = bgOpacity
            sobelNeonUniforms.mixAmount = mixAmount

            let pyramidOut = try encodeSobelNeonPyramid(
                input: input,
                uniforms: &sobelNeonUniforms,
                commandBuffer: commandBuffer
            )
            sobelEdgeTex = pyramidOut.edgeFull
            glowResultTex = pyramidOut.glow
        }

        let pass = makeClearRenderPass(target: output)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)

        switch effect.effectID {
        // =========================================================================
        // Part 1 Effects (#1 - #19)
        // =========================================================================
        case .motionTile:
            var u = MotionTileUniforms()
            u.tileWidth = evaluator.float("tileWidth", in: effect, at: time)
            u.tileHeight = evaluator.float("tileHeight", in: effect, at: time)
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.mirrorEdges = evaluator.bool("mirrorEdges", in: effect, at: time) ? 1 : 0
            u.phaseRadians = degToRad(evaluator.float("phase", in: effect, at: time))
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<MotionTileUniforms>.stride, index: 0)

        case .cameraShake:
            var u = CameraShakeUniforms()
            u.frequency = evaluator.float("frequency", in: effect, at: time)
            u.amplitude = evaluator.float("amplitude", in: effect, at: time)
            u.xWeight = evaluator.float("xWeight", in: effect, at: time)
            u.yWeight = evaluator.float("yWeight", in: effect, at: time)
            u.rotWeight = evaluator.float("rotWeight", in: effect, at: time)
            u.zoomWeight = evaluator.float("zoomWeight", in: effect, at: time)
            u.skewWeight = evaluator.float("skewWeight", in: effect, at: time)
            u.seed = UInt32(max(0, evaluator.int("seed", in: effect, at: time)))
            u.motionBlurSamples = UInt32(min(max(1, evaluator.int("motionBlurSamples", in: effect, at: time)), 32))
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<CameraShakeUniforms>.stride, index: 0)

        case .twitchJitter:
            var u = TwitchJitterUniforms()
            u.speed = evaluator.float("speed", in: effect, at: time)
            u.amount = evaluator.float("amount", in: effect, at: time)
            u.scaleSpike = evaluator.float("scaleSpike", in: effect, at: time)
            u.positionSpike = evaluator.float("positionSpike", in: effect, at: time)
            u.exposureFlash = evaluator.float("exposureFlash", in: effect, at: time)
            u.rgbSplit = evaluator.float("rgbSplit", in: effect, at: time)
            u.seed = UInt32(max(0, evaluator.int("seed", in: effect, at: time)))
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<TwitchJitterUniforms>.stride, index: 0)

        case .directionalRadialBlur:
            var u = MotionZoomBlurUniforms()
            u.mode = evaluator.enumOption("mode", in: effect, at: time) == "directional" ? 0 : 1
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.distance = evaluator.float("distance", in: effect, at: time)
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.samples = UInt32(min(max(1, evaluator.int("samples", in: effect, at: time)), 32))
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<MotionZoomBlurUniforms>.stride, index: 0)

        case .spinSwirlTransition:
            var u = SpinSwirlUniforms()
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.swirlStrength = evaluator.float("swirlStrength", in: effect, at: time)
            u.radialBlur = evaluator.float("radialBlur", in: effect, at: time)
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.mirrorEdges = evaluator.bool("mirrorEdges", in: effect, at: time) ? 1 : 0
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<SpinSwirlUniforms>.stride, index: 0)

        case .cube3D:
            var u = Cube3DUniforms()
            let rx = TransformMath3D.rotationX(degToRad(evaluator.float("rotX", in: effect, at: time)))
            let ry = TransformMath3D.rotationY(degToRad(evaluator.float("rotY", in: effect, at: time)))
            let rz = TransformMath3D.rotationZ(degToRad(evaluator.float("rotZ", in: effect, at: time)))
            u.invRotMatrix = simd_transpose(simd_mul(rz, simd_mul(ry, rx)))
            u.perspectiveFOVRadians = degToRad(evaluator.float("perspectiveFOV", in: effect, at: time))
            u.spacing = evaluator.float("spacing", in: effect, at: time)
            u.lightIntensity = evaluator.float("lightIntensity", in: effect, at: time)
            u.shadowStrength = evaluator.float("shadowStrength", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            for (idx, key) in ["front", "back", "left", "right", "top", "bottom"].enumerated() {
                encoder.setFragmentTexture(auxiliaryTextures[key] ?? input, index: idx)
            }
            encoder.setFragmentBytes(&u, length: MemoryLayout<Cube3DUniforms>.stride, index: 0)

        case .flipPageCurl3D:
            var u = FlipPageCurl3DUniforms()
            u.style = switch evaluator.enumOption("style", in: effect, at: time) {
            case "pageCurl": 1
            case "cardFold": 2
            default: 0
            }
            u.axis = switch evaluator.enumOption("axis", in: effect, at: time) {
            case "vertical": 1
            case "diagonal": 2
            default: 0
            }
            u.progress = evaluator.float("progress", in: effect, at: time)
            u.curlRadius = evaluator.float("curlRadius", in: effect, at: time)
            u.perspectiveFOVRadians = degToRad(evaluator.float("perspectiveFOV", in: effect, at: time))
            u.specularStrength = evaluator.float("specularStrength", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentTexture(auxiliaryTextures["backface"] ?? input, index: 1)
            encoder.setFragmentBytes(&u, length: MemoryLayout<FlipPageCurl3DUniforms>.stride, index: 0)

        case .splitScreenGrid:
            var u = SplitScreenGridUniforms()
            u.layout = switch evaluator.enumOption("layout", in: effect, at: time) {
            case "1x2": 0
            case "2x1": 1
            case "2x2": 2
            case "3x3": 3
            case "4x4": 4
            case "diagonal": 5
            case "radial": 6
            default: 2
            }
            u.cellDelay = evaluator.float("cellDelay", in: effect, at: time)
            u.dividerWidth = evaluator.float("dividerWidth", in: effect, at: time)
            u.dividerColor = evaluator.color("dividerColor", in: effect, at: time).simd4
            u.cellScale = evaluator.float("cellScale", in: effect, at: time)
            u.phase = evaluator.float("phase", in: effect, at: time)
            if let ring = temporalState {
                u.historyCount = ring.historyCount
                u.currentSlice = ring.currentSlice
                u.ringCapacity = ring.ringCapacity
                encoder.setFragmentTexture(ring.arrayTexture, index: 0)
            }
            encoder.setFragmentTexture(input, index: 1)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentBytes(&u, length: MemoryLayout<SplitScreenGridUniforms>.stride, index: 0)

        case .echoGhostTrail:
            var u = EchoGhostTrailUniforms()
            u.echoCount = UInt32(min(max(1, evaluator.int("echoCount", in: effect, at: time)), 16))
            u.decay = evaluator.float("decay", in: effect, at: time)
            u.frameDelay = UInt32(min(max(1, evaluator.int("frameDelay", in: effect, at: time)), 10))
            u.blendMode = switch evaluator.enumOption("blendMode", in: effect, at: time) {
            case "add": 0
            case "screen": 1
            case "normal": 2
            case "lighten": 3
            default: 1
            }
            if let ring = temporalState {
                u.historyCount = ring.historyCount
                u.currentSlice = ring.currentSlice
                u.ringCapacity = ring.ringCapacity
                encoder.setFragmentTexture(ring.arrayTexture, index: 0)
            }
            encoder.setFragmentTexture(input, index: 1)
            u.mixAmount = mixAmount
            encoder.setFragmentBytes(&u, length: MemoryLayout<EchoGhostTrailUniforms>.stride, index: 0)

        case .slitScanTimeDisplacement:
            var u = SlitScanUniforms()
            u.pattern = switch evaluator.enumOption("pattern", in: effect, at: time) {
            case "vertical": 0
            case "horizontal": 1
            case "radial": 2
            case "luminance": 3
            default: 0
            }
            u.maxFrameOffset = UInt32(min(max(1, evaluator.int("maxFrameOffset", in: effect, at: time)), 30))
            u.waveFrequency = evaluator.float("waveFrequency", in: effect, at: time)
            u.phase = evaluator.float("phase", in: effect, at: time)
            if let ring = temporalState {
                u.historyCount = ring.historyCount
                u.currentSlice = ring.currentSlice
                u.ringCapacity = ring.ringCapacity
                encoder.setFragmentTexture(ring.arrayTexture, index: 0)
            }
            encoder.setFragmentTexture(input, index: 1)
            u.mixAmount = mixAmount
            encoder.setFragmentBytes(&u, length: MemoryLayout<SlitScanUniforms>.stride, index: 0)

        case .waveWarp:
            var u = WaveWarpUniforms()
            u.waveType = switch evaluator.enumOption("waveType", in: effect, at: time) {
            case "square": 1
            case "triangle": 2
            case "sawtooth": 3
            default: 0
            }
            u.height = evaluator.float("height", in: effect, at: time)
            u.width = evaluator.float("width", in: effect, at: time)
            u.directionRadians = degToRad(evaluator.float("direction", in: effect, at: time))
            u.speed = evaluator.float("speed", in: effect, at: time)
            u.phase = evaluator.float("phase", in: effect, at: time)
            u.pinEdges = evaluator.bool("pinEdges", in: effect, at: time) ? 1 : 0
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<WaveWarpUniforms>.stride, index: 0)

        case .ripple:
            var u = RippleUniforms()
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.radius = evaluator.float("radius", in: effect, at: time)
            u.amplitude = evaluator.float("amplitude", in: effect, at: time)
            u.frequency = evaluator.float("frequency", in: effect, at: time)
            u.damping = evaluator.float("damping", in: effect, at: time)
            u.speed = evaluator.float("speed", in: effect, at: time)
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<RippleUniforms>.stride, index: 0)

        case .turbulentDisplace:
            var u = TurbulentDisplaceUniforms()
            u.amount = evaluator.float("amount", in: effect, at: time)
            u.size = evaluator.float("size", in: effect, at: time)
            u.complexity = UInt32(min(max(1, evaluator.int("complexity", in: effect, at: time)), 8))
            u.evolution = evaluator.float("evolution", in: effect, at: time)
            u.offset = evaluator.point2D("offset", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<TurbulentDisplaceUniforms>.stride, index: 0)

        case .pinchBulgeTwirl:
            var u = PinchBulgeTwirlUniforms()
            u.mode = evaluator.enumOption("mode", in: effect, at: time) == "twirlVortex" ? 1 : 0
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.radius = evaluator.float("radius", in: effect, at: time)
            u.strength = evaluator.float("strength", in: effect, at: time)
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<PinchBulgeTwirlUniforms>.stride, index: 0)

        case .fisheyeLens:
            var u = FisheyeLensUniforms()
            u.fov = evaluator.float("fov", in: effect, at: time)
            u.chromaticFringe = evaluator.float("chromaticFringe", in: effect, at: time)
            u.zoom = evaluator.float("zoom", in: effect, at: time)
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<FisheyeLensUniforms>.stride, index: 0)

        case .perspectiveCornerPin:
            let tl = evaluator.point2D("topLeft", in: effect, at: time)
            let tr = evaluator.point2D("topRight", in: effect, at: time)
            let bl = evaluator.point2D("bottomLeft", in: effect, at: time)
            let br = evaluator.point2D("bottomRight", in: effect, at: time)
            let homography = PerspectiveHomography.computeDestinationToSource(
                topLeft: tl, topRight: tr, bottomLeft: bl, bottomRight: br
            )
            var u = CornerPinUniforms()
            u.invHomographyCol0 = SIMD4<Float>(homography.columns.0.x, homography.columns.0.y, homography.columns.0.z, 0)
            u.invHomographyCol1 = SIMD4<Float>(homography.columns.1.x, homography.columns.1.y, homography.columns.1.z, 0)
            u.invHomographyCol2 = SIMD4<Float>(homography.columns.2.x, homography.columns.2.y, homography.columns.2.z, 0)
            u.corners01 = SIMD4<Float>(tl.x, tl.y, tr.x, tr.y)
            u.corners23 = SIMD4<Float>(bl.x, bl.y, br.x, br.y)
            u.perspectiveCorrect = evaluator.bool("perspectiveCorrect", in: effect, at: time) ? 1 : 0
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<CornerPinUniforms>.stride, index: 0)

        case .liquifyMesh:
            var u = LiquifyMeshUniforms()
            u.intensity = evaluator.float("intensity", in: effect, at: time)
            u.smoothEdges = evaluator.bool("smoothEdges", in: effect, at: time) ? 1 : 0
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentTexture(liquifyTex ?? input, index: 1)
            encoder.setFragmentBytes(&u, length: MemoryLayout<LiquifyMeshUniforms>.stride, index: 0)

        case .mirrorKaleidoscope:
            var u = MirrorKaleidoscopeUniforms()
            u.mode = switch evaluator.enumOption("mode", in: effect, at: time) {
            case "mirrorH": 0
            case "mirrorV": 1
            case "mirrorQuad": 2
            default: 3
            }
            u.segments = UInt32(min(max(2, evaluator.int("segments", in: effect, at: time)), 32))
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.zoom = evaluator.float("zoom", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<MirrorKaleidoscopeUniforms>.stride, index: 0)

        case .spherizeCylinderWrap:
            var u = SpherizeCylinderUniforms()
            u.shape = switch evaluator.enumOption("shape", in: effect, at: time) {
            case "cylinderV": 1
            case "cylinderH": 2
            default: 0
            }
            u.radius = evaluator.float("radius", in: effect, at: time)
            u.rotXRadians = degToRad(evaluator.float("rotX", in: effect, at: time))
            u.rotYRadians = degToRad(evaluator.float("rotY", in: effect, at: time))
            u.shading = evaluator.float("shading", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<SpherizeCylinderUniforms>.stride, index: 0)

        // =========================================================================
        // Part 2 Effects (#20 - #39)
        // =========================================================================
        case .dualKawaseGlow:
            var u = DualKawaseGlowUniforms()
            u.threshold = evaluator.float("threshold", in: effect, at: time)
            u.radius = evaluator.float("radius", in: effect, at: time)
            u.intensity = evaluator.float("intensity", in: effect, at: time)
            u.tintColor = evaluator.color("tintColor", in: effect, at: time).simd4
            u.innerGlow = evaluator.bool("innerGlow", in: effect, at: time) ? 1 : 0
            u.blendMode = switch evaluator.enumOption("blendMode", in: effect, at: time) {
            case "screen": 1
            case "softLight": 2
            default: 0
            }
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentTexture(glowResultTex ?? input, index: 1)
            encoder.setFragmentBytes(&u, length: MemoryLayout<DualKawaseGlowUniforms>.stride, index: 0)

        case .volumetricLightRays:
            var u = VolumetricLightRaysUniforms()
            u.source = evaluator.point2D("source", in: effect, at: time)
            u.rayLength = evaluator.float("rayLength", in: effect, at: time)
            u.brightness = evaluator.float("brightness", in: effect, at: time)
            u.shimmer = evaluator.float("shimmer", in: effect, at: time)
            u.rayColor = evaluator.color("rayColor", in: effect, at: time).simd4
            u.threshold = evaluator.float("threshold", in: effect, at: time)
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<VolumetricLightRaysUniforms>.stride, index: 0)

        case .lensFlareAnamorphic:
            var u = LensFlareAnamorphicUniforms()
            u.intensity = evaluator.float("intensity", in: effect, at: time)
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.threshold = evaluator.float("threshold", in: effect, at: time)
            u.color = evaluator.color("color", in: effect, at: time).simd4
            u.streakLength = evaluator.float("streakLength", in: effect, at: time)
            u.source = evaluator.point2D("source", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<LensFlareAnamorphicUniforms>.stride, index: 0)

        case .rgbSplitChromatic:
            var u = RGBSplitChromaticUniforms()
            u.mode = switch evaluator.enumOption("mode", in: effect, at: time) {
            case "linear": 0
            case "barrel": 2
            default: 1
            }
            u.redOffset = evaluator.float("redOffset", in: effect, at: time)
            u.greenOffset = evaluator.float("greenOffset", in: effect, at: time)
            u.blueOffset = evaluator.float("blueOffset", in: effect, at: time)
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<RGBSplitChromaticUniforms>.stride, index: 0)

        case .prismSpectral:
            var u = PrismSpectralUniforms()
            u.dispersion = evaluator.float("dispersion", in: effect, at: time)
            u.samples = UInt32(min(max(3, evaluator.int("samples", in: effect, at: time)), 16))
            u.edgeThreshold = evaluator.float("edgeThreshold", in: effect, at: time)
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<PrismSpectralUniforms>.stride, index: 0)

        case .beatFlashStrobe:
            var u = BeatFlashStrobeUniforms()
            u.intensity = evaluator.float("intensity", in: effect, at: time)
            u.flashColor = evaluator.color("flashColor", in: effect, at: time).simd4
            u.decayCurve = evaluator.float("decayCurve", in: effect, at: time)
            u.blendMode = switch evaluator.enumOption("blendMode", in: effect, at: time) {
            case "screen": 1
            case "normal": 2
            default: 0
            }
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<BeatFlashStrobeUniforms>.stride, index: 0)

        case .colorGradingSuite:
            var u = ColorGradingSuiteUniforms()
            u.exposure = evaluator.float("exposure", in: effect, at: time)
            u.brightness = evaluator.float("brightness", in: effect, at: time)
            u.contrast = evaluator.float("contrast", in: effect, at: time)
            u.highlights = evaluator.float("highlights", in: effect, at: time)
            u.shadows = evaluator.float("shadows", in: effect, at: time)
            u.whites = evaluator.float("whites", in: effect, at: time)
            u.blacks = evaluator.float("blacks", in: effect, at: time)
            u.saturation = evaluator.float("saturation", in: effect, at: time)
            u.vibrance = evaluator.float("vibrance", in: effect, at: time)
            u.temperature = evaluator.float("temperature", in: effect, at: time)
            u.tint = evaluator.float("tint", in: effect, at: time)
            u.hueShiftRadians = degToRad(evaluator.float("hueShift", in: effect, at: time))
            u.gamma = evaluator.float("gamma", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<ColorGradingSuiteUniforms>.stride, index: 0)

        case .colorizeDuotoneTritone:
            var u = ColorizeGradientMapUniforms()
            u.mode = switch evaluator.enumOption("mode", in: effect, at: time) {
            case "colorize": 0
            case "tritone": 2
            default: 1
            }
            u.shadowColor = evaluator.color("shadowColor", in: effect, at: time).simd4
            u.midtoneColor = evaluator.color("midtoneColor", in: effect, at: time).simd4
            u.highlightColor = evaluator.color("highlightColor", in: effect, at: time).simd4
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<ColorizeGradientMapUniforms>.stride, index: 0)

        case .selectiveColorIsolation:
            var u = SelectiveColorUniforms()
            u.targetHueDegrees = evaluator.float("targetHue", in: effect, at: time)
            u.hueToleranceDegrees = evaluator.float("hueTolerance", in: effect, at: time)
            u.softness = evaluator.float("softness", in: effect, at: time)
            u.backgroundDesaturation = evaluator.float("backgroundDesaturation", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<SelectiveColorUniforms>.stride, index: 0)

        case .invertSolarizePosterize:
            var u = InvertSolarizePosterizeUniforms()
            u.mode = switch evaluator.enumOption("mode", in: effect, at: time) {
            case "invert": 0
            case "posterize": 2
            case "threshold": 3
            default: 1
            }
            u.solarizeThreshold = evaluator.float("solarizeThreshold", in: effect, at: time)
            u.posterizeLevels = UInt32(min(max(2, evaluator.int("posterizeLevels", in: effect, at: time)), 32))
            u.inkThreshold = evaluator.float("inkThreshold", in: effect, at: time)
            u.softness = evaluator.float("softness", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<InvertSolarizePosterizeUniforms>.stride, index: 0)

        case .lut3DImporter:
            let assetID = evaluator.evaluateValue("lutAsset", in: effect, at: time).lutReferenceValue
            let entry = try lutCache.entry(for: assetID)
            var u = LUT3DUniforms()
            u.domainMin = SIMD4<Float>(entry.lut.domainMin.x, entry.lut.domainMin.y, entry.lut.domainMin.z, 0)
            u.domainMax = SIMD4<Float>(entry.lut.domainMax.x, entry.lut.domainMax.y, entry.lut.domainMax.z, 1)
            u.intensity = evaluator.float("intensity", in: effect, at: time)
            u.preGamma = evaluator.float("preGamma", in: effect, at: time)
            u.lutSize = UInt32(entry.lut.dimension)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentTexture(entry.texture, index: 1)
            encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 1)
            encoder.setFragmentBytes(&u, length: MemoryLayout<LUT3DUniforms>.stride, index: 0)

        case .vhsAnalogTape:
            var u = VHSAnalogTapeUniforms()
            u.scanlineIntensity = evaluator.float("scanlineIntensity", in: effect, at: time)
            u.trackingDistortion = evaluator.float("trackingDistortion", in: effect, at: time)
            u.trackingPosition = evaluator.float("trackingPosition", in: effect, at: time)
            u.chromaBleed = evaluator.float("chromaBleed", in: effect, at: time)
            u.tapeJitter = evaluator.float("tapeJitter", in: effect, at: time)
            u.staticSnow = evaluator.float("staticSnow", in: effect, at: time)
            u.showOSD = evaluator.bool("showOSD", in: effect, at: time) ? 1 : 0
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<VHSAnalogTapeUniforms>.stride, index: 0)

        case .crtMonitor:
            var u = CRTMonitorUniforms()
            u.curvature = evaluator.float("curvature", in: effect, at: time)
            u.phosphorGrille = evaluator.float("phosphorGrille", in: effect, at: time)
            u.scanlines = evaluator.float("scanlines", in: effect, at: time)
            u.vignette = evaluator.float("vignette", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<CRTMonitorUniforms>.stride, index: 0)

        case .digitalGlitchDatamosh:
            var u = DigitalGlitchUniforms()
            u.sliceDisplacement = evaluator.float("sliceDisplacement", in: effect, at: time)
            u.macroblockCorruption = evaluator.float("macroblockCorruption", in: effect, at: time)
            u.channelDesync = evaluator.float("channelDesync", in: effect, at: time)
            u.speed = evaluator.float("speed", in: effect, at: time)
            u.seed = UInt32(max(0, evaluator.int("seed", in: effect, at: time)))
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            if let ring = temporalState {
                u.historyCount = ring.historyCount
                u.currentSlice = ring.currentSlice
                u.ringCapacity = ring.ringCapacity
                encoder.setFragmentTexture(ring.arrayTexture, index: 0)
            }
            encoder.setFragmentTexture(input, index: 1)
            encoder.setFragmentBytes(&u, length: MemoryLayout<DigitalGlitchUniforms>.stride, index: 0)

        case .pixelateMosaicHex:
            var u = PixelateMosaicHexUniforms()
            u.gridShape = evaluator.enumOption("gridShape", in: effect, at: time) == "hexagonal" ? 1 : 0
            u.blockSize = evaluator.float("blockSize", in: effect, at: time)
            u.sharpness = evaluator.float("sharpness", in: effect, at: time)
            u.textureSize = SIMD2<Float>(Float(max(1, input.width)), Float(max(1, input.height)))
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<PixelateMosaicHexUniforms>.stride, index: 0)

        case .halftoneComicCrosshatch:
            var u = HalftoneComicUniforms()
            u.style = switch evaluator.enumOption("style", in: effect, at: time) {
            case "monoDots": 1
            case "crosshatch": 2
            default: 0
            }
            u.dotSize = evaluator.float("dotSize", in: effect, at: time)
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.inkContrast = evaluator.float("inkContrast", in: effect, at: time)
            u.paperColor = evaluator.color("paperColor", in: effect, at: time).simd4
            u.textureSize = SIMD2<Float>(Float(max(1, input.width)), Float(max(1, input.height)))
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<HalftoneComicUniforms>.stride, index: 0)

        case .neonEdgeDetect:
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentTexture(sobelEdgeTex ?? input, index: 1)
            encoder.setFragmentTexture(glowResultTex ?? input, index: 2)
            encoder.setFragmentBytes(&sobelNeonUniforms, length: MemoryLayout<NeonEdgeDetectUniforms>.stride, index: 0)

        case .filmGrainDust:
            var u = FilmGrainDustUniforms()
            u.is16mm = evaluator.enumOption("gauge", in: effect, at: time) == "16mm" ? 1 : 0
            u.grainAmount = evaluator.float("grainAmount", in: effect, at: time)
            u.scratchDensity = evaluator.float("scratchDensity", in: effect, at: time)
            u.dustAmount = evaluator.float("dustAmount", in: effect, at: time)
            u.gateWeave = evaluator.float("gateWeave", in: effect, at: time)
            u.seed = UInt32(max(0, evaluator.int("seed", in: effect, at: time)))
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<FilmGrainDustUniforms>.stride, index: 0)

        case .vignetteBorder:
            var u = VignetteBorderUniforms()
            u.shape = evaluator.enumOption("shape", in: effect, at: time) == "rectangle" ? 1 : 0
            u.size = evaluator.float("size", in: effect, at: time)
            u.roundness = evaluator.float("roundness", in: effect, at: time)
            u.feather = evaluator.float("feather", in: effect, at: time)
            u.vignetteColor = evaluator.color("color", in: effect, at: time).simd4
            u.borderWidth = evaluator.float("borderWidth", in: effect, at: time)
            u.borderColor = evaluator.color("borderColor", in: effect, at: time).simd4
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<VignetteBorderUniforms>.stride, index: 0)

        case .sparkleGlitterStarburst:
            break

        case .kuwaharaOilPaint:
            var u = KuwaharaOilPaintUniforms()
            u.radius = UInt32(min(max(2, evaluator.int("radius", in: effect, at: time)), 8))
            u.sharpness = evaluator.float("sharpness", in: effect, at: time)
            u.saturationBoost = evaluator.float("saturationBoost", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<KuwaharaOilPaintUniforms>.stride, index: 0)

        case .thermalInfrared:
            var u = ThermalInfraredUniforms()
            u.palette = switch evaluator.enumOption("palette", in: effect, at: time) {
            case "predator": 1
            case "nightVision": 2
            case "plasma": 3
            default: 0
            }
            u.contrast = evaluator.float("contrast", in: effect, at: time)
            u.heatShift = evaluator.float("heatShift", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<ThermalInfraredUniforms>.stride, index: 0)

        case .pencilSketchCharcoal:
            var u = PencilSketchUniforms()
            u.paperTint = evaluator.color("paperTint", in: effect, at: time).simd4
            u.inkColor = evaluator.color("inkColor", in: effect, at: time).simd4
            u.strokeDensity = evaluator.float("strokeDensity", in: effect, at: time)
            u.edgeStrength = evaluator.float("edgeStrength", in: effect, at: time)
            u.colorBlend = evaluator.float("colorBlend", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<PencilSketchUniforms>.stride, index: 0)

        case .embossMetallicRelief:
            var u = EmbossReliefUniforms()
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.depth = evaluator.float("depth", in: effect, at: time)
            u.ambient = evaluator.float("ambient", in: effect, at: time)
            u.mixAmount = mixAmount
            u.metallic = evaluator.bool("metallic", in: effect, at: time) ? 1 : 0
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<EmbossReliefUniforms>.stride, index: 0)

        case .tiltShiftMiniature:
            var u = TiltShiftBlurUniforms()
            u.focusCenter = evaluator.point2D("focusCenter", in: effect, at: time)
            u.focusWidth = evaluator.float("focusWidth", in: effect, at: time)
            u.angleRadians = degToRad(evaluator.float("angle", in: effect, at: time))
            u.blurStrength = evaluator.float("blurStrength", in: effect, at: time)
            u.saturationBoost = evaluator.float("saturationBoost", in: effect, at: time)
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<TiltShiftBlurUniforms>.stride, index: 0)

        case .bokehBlur:
            var u = BokehBlurUniforms()
            u.radius = evaluator.float("radius", in: effect, at: time)
            u.highlightBoost = evaluator.float("highlightBoost", in: effect, at: time)
            u.threshold = evaluator.float("threshold", in: effect, at: time)
            u.mixAmount = mixAmount
            u.apertureBlades = UInt32(min(max(5, evaluator.int("apertureBlades", in: effect, at: time)), 9))
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<BokehBlurUniforms>.stride, index: 0)

        case .kaleidoTunnel:
            var u = KaleidoTunnelUniforms()
            u.center = evaluator.point2D("center", in: effect, at: time)
            u.zoomSpeed = evaluator.float("zoomSpeed", in: effect, at: time)
            u.twist = evaluator.float("twist", in: effect, at: time)
            u.depthFog = evaluator.float("depthFog", in: effect, at: time)
            u.timeSeconds = timeSec
            u.segments = UInt32(min(max(3, evaluator.int("segments", in: effect, at: time)), 24))
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<KaleidoTunnelUniforms>.stride, index: 0)

        case .laserScanSweep:
            var u = LaserScanSweepUniforms()
            u.laserColor = evaluator.color("laserColor", in: effect, at: time).simd4
            u.mode = switch evaluator.enumOption("mode", in: effect, at: time) {
            case "verticalScan": 1
            case "cyberGrid": 2
            case "radarRing": 3
            default: 0
            }
            u.speed = evaluator.float("speed", in: effect, at: time)
            u.lineWidth = evaluator.float("lineWidth", in: effect, at: time)
            u.glowIntensity = evaluator.float("glowIntensity", in: effect, at: time)
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<LaserScanSweepUniforms>.stride, index: 0)

        case .rainGlassCondensation:
            var u = RainGlassUniforms()
            u.dropDensity = evaluator.float("dropDensity", in: effect, at: time)
            u.dropSize = evaluator.float("dropSize", in: effect, at: time)
            u.streakSpeed = evaluator.float("streakSpeed", in: effect, at: time)
            u.refraction = evaluator.float("refraction", in: effect, at: time)
            u.fogBlur = evaluator.float("fogBlur", in: effect, at: time)
            u.timeSeconds = timeSec
            u.mixAmount = mixAmount
            u.aspectRatio = aspect
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<RainGlassUniforms>.stride, index: 0)

        case .cartoonCelShader:
            var u = CartoonCelUniforms()
            u.outlineColor = evaluator.color("outlineColor", in: effect, at: time).simd4
            u.colorBands = UInt32(min(max(2, evaluator.int("colorBands", in: effect, at: time)), 12))
            u.outlineThreshold = evaluator.float("outlineThreshold", in: effect, at: time)
            u.outlineThickness = evaluator.float("outlineThickness", in: effect, at: time)
            u.saturationBoost = evaluator.float("saturationBoost", in: effect, at: time)
            u.mixAmount = mixAmount
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<CartoonCelUniforms>.stride, index: 0)

        case .ghostColorEcho:
            var u = GhostColorEchoUniforms()
            u.tintStart = evaluator.color("tintStart", in: effect, at: time).simd4
            u.tintEnd = evaluator.color("tintEnd", in: effect, at: time).simd4
            u.offset = SIMD2<Float>(
                evaluator.float("offsetX", in: effect, at: time),
                evaluator.float("offsetY", in: effect, at: time)
            )
            u.decay = evaluator.float("decay", in: effect, at: time)
            u.mixAmount = mixAmount
            u.echoLayers = UInt32(min(max(2, evaluator.int("echoLayers", in: effect, at: time)), 8))
            encoder.setFragmentTexture(input, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<GhostColorEchoUniforms>.stride, index: 0)
        }

        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    // MARK: - Multi-Pass Dual-Kawase & Compute Encoders

    private func encodeGlowPyramid(
        input: any MTLTexture,
        threshold: Float,
        radius: Float,
        commandBuffer: any MTLCommandBuffer
    ) throws -> any MTLTexture {
        let w0 = max(1, input.width / 2)
        let h0 = max(1, input.height / 2)
        let format = input.pixelFormat

        var borrowed: [any MTLTexture] = []
        func borrow(_ w: Int, _ h: Int) throws -> any MTLTexture {
            let t = try pyramidPool.acquire(device: deviceContext.device, width: w, height: h, pixelFormat: format)
            borrowed.append(t)
            return t
        }

        let mip0 = try borrow(w0, h0)
        let mip1 = try borrow(max(1, w0 / 2), max(1, h0 / 2))
        let mip2 = try borrow(max(1, w0 / 4), max(1, h0 / 4))
        let mip3 = try borrow(max(1, w0 / 8), max(1, h0 / 8))
        let up2 = try borrow(max(1, w0 / 4), max(1, h0 / 4))
        let up1 = try borrow(max(1, w0 / 2), max(1, h0 / 2))
        let up0 = try borrow(w0, h0)

        let pool = pyramidPool
        let releaseBox = ShaderTextureReleaseBox(textures: borrowed)
        commandBuffer.addCompletedHandler { _ in
            pool.release(releaseBox.textures)
        }

        let offset = max(0.25, radius * 3.5)
        try encodeKawaseStep(pipeline: glowPrefilterPipeline, src: input, dst: mip0, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseDownsamplePipeline, src: mip0, dst: mip1, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseDownsamplePipeline, src: mip1, dst: mip2, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseDownsamplePipeline, src: mip2, dst: mip3, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseUpsamplePipeline, src: mip3, dst: up2, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseUpsamplePipeline, src: up2, dst: up1, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseUpsamplePipeline, src: up1, dst: up0, offset: offset, threshold: threshold, commandBuffer: commandBuffer)
        return up0
    }

    private func encodeSobelNeonPyramid(
        input: any MTLTexture,
        uniforms: inout NeonEdgeDetectUniforms,
        commandBuffer: any MTLCommandBuffer
    ) throws -> (edgeFull: any MTLTexture, glow: any MTLTexture) {
        let w = max(1, input.width)
        let h = max(1, input.height)
        let format = input.pixelFormat

        var borrowed: [any MTLTexture] = []
        func borrow(_ tw: Int, _ th: Int) throws -> any MTLTexture {
            let t = try pyramidPool.acquire(device: deviceContext.device, width: tw, height: th, pixelFormat: format)
            borrowed.append(t)
            return t
        }

        let edgeFull = try borrow(w, h)
        let mip0 = try borrow(max(1, w / 2), max(1, h / 2))
        let mip1 = try borrow(max(1, w / 4), max(1, h / 4))
        let mip2 = try borrow(max(1, w / 8), max(1, h / 8))
        let up1 = try borrow(max(1, w / 4), max(1, h / 4))
        let up0 = try borrow(max(1, w / 2), max(1, h / 2))

        let pool = pyramidPool
        let releaseBox = ShaderTextureReleaseBox(textures: borrowed)
        commandBuffer.addCompletedHandler { _ in
            pool.release(releaseBox.textures)
        }

        // Full-res Sobel pass
        let sobelPass = makeClearRenderPass(target: edgeFull)
        guard let sobelEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: sobelPass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        sobelEncoder.setRenderPipelineState(sobelEdgePrefilterPipeline)
        sobelEncoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        sobelEncoder.setFragmentTexture(input, index: 0)
        sobelEncoder.setFragmentBytes(&uniforms, length: MemoryLayout<NeonEdgeDetectUniforms>.stride, index: 0)
        sobelEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        sobelEncoder.endEncoding()

        // Kawase halo pyramid over Sobel edge map
        let offset = max(0.35, uniforms.glowRadius * 3.0)
        try encodeKawaseStep(pipeline: kawaseDownsamplePipeline, src: edgeFull, dst: mip0, offset: offset, threshold: 0.0, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseDownsamplePipeline, src: mip0, dst: mip1, offset: offset, threshold: 0.0, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseDownsamplePipeline, src: mip1, dst: mip2, offset: offset, threshold: 0.0, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseUpsamplePipeline, src: mip2, dst: up1, offset: offset, threshold: 0.0, commandBuffer: commandBuffer)
        try encodeKawaseStep(pipeline: kawaseUpsamplePipeline, src: up1, dst: up0, offset: offset, threshold: 0.0, commandBuffer: commandBuffer)

        return (edgeFull, up0)
    }

    private func encodeKawaseStep(
        pipeline: any MTLRenderPipelineState,
        src: any MTLTexture,
        dst: any MTLTexture,
        offset: Float,
        threshold: Float,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        var u = KawasePassUniforms(
            texelSize: SIMD2<Float>(1.0 / Float(max(1, src.width)), 1.0 / Float(max(1, src.height))),
            offset: offset,
            threshold: threshold
        )
        let pass = makeClearRenderPass(target: dst)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        encoder.setFragmentTexture(src, index: 0)
        encoder.setFragmentBytes(&u, length: MemoryLayout<KawasePassUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeSparkleCompute(
        effect: EffectInstance,
        input: any MTLTexture,
        output: any MTLTexture,
        time: MediaTime,
        aspect: Float,
        mixAmount: Float,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        var u = SparkleGlitterUniforms()
        u.threshold = evaluator.float("threshold", in: effect, at: time)
        u.sixPoint = evaluator.enumOption("starPoints", in: effect, at: time) == "sixPoint" ? 1 : 0
        u.rayLength = evaluator.float("rayLength", in: effect, at: time)
        u.intensity = evaluator.float("intensity", in: effect, at: time)
        u.twinkleSpeed = evaluator.float("twinkleSpeed", in: effect, at: time)
        u.tintColor = evaluator.color("tintColor", in: effect, at: time).simd4
        u.timeSeconds = Float(time.seconds)
        u.mixAmount = mixAmount
        u.aspectRatio = aspect

        guard let compute = commandBuffer.makeComputeCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        compute.setComputePipelineState(sparkleComputePipeline)
        compute.setTexture(input, index: 0)
        compute.setTexture(output, index: 1)
        compute.setSamplerState(deviceContext.linearClampSampler, index: 0)
        compute.setBytes(&u, length: MemoryLayout<SparkleGlitterUniforms>.stride, index: 0)

        let w = sparkleComputePipeline.threadExecutionWidth
        let h = max(1, sparkleComputePipeline.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadgroups = MTLSize(
            width: (output.width + w - 1) / w,
            height: (output.height + h - 1) / h,
            depth: 1
        )
        compute.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        compute.endEncoding()
    }

    private func makeClearRenderPass(target: any MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        return pass
    }

    private func blitCopy(
        from source: any MTLTexture,
        to destination: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            throw OpenStarMetalError.renderEncoderCreationFailed
        }
        let w = min(source.width, destination.width)
        let h = min(source.height, destination.height)
        blit.copy(
            from: source,
            sourceSlice: 0,
            sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: w, height: h, depth: 1),
            to: destination,
            destinationSlice: 0,
            destinationLevel: 0,
            destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
        )
        blit.endEncoding()
    }

    private func degToRad(_ degrees: Float) -> Float {
        degrees * (.pi / 180.0)
    }
}
