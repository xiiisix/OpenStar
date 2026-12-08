import Foundation
import Metal
import simd
import OpenStarCore
import OpenStarMetal

/// GPU renderer executing all 9 `TransitionKind` Video Star / NLE transitions between
/// outgoing (`texA`) and incoming (`texB`) clip frames with cubic-Bezier / elastic / bounce easing.
public final class MetalTransitionRenderer: @unchecked Sendable {
    public let deviceContext: MetalDeviceContext
    public let library: any MTLLibrary
    private let pipelineState: any MTLRenderPipelineState

    public init(deviceContext: MetalDeviceContext) throws {
        let lib = try MotionShaderLibraryLoader.loadLibrary(for: deviceContext.device)
        guard let vFn = lib.makeFunction(name: "openstar_motionFullscreenVertex") else {
            throw OpenStarMotionError.shaderFunctionNotFound("openstar_motionFullscreenVertex")
        }
        guard let fFn = lib.makeFunction(name: "openstar_transitionFragment") else {
            throw OpenStarMotionError.shaderFunctionNotFound("openstar_transitionFragment")
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vFn
        desc.fragmentFunction = fFn
        desc.colorAttachments[0].pixelFormat = deviceContext.colorPixelFormat
        desc.colorAttachments[0].isBlendingEnabled = false

        do {
            self.pipelineState = try deviceContext.device.makeRenderPipelineState(descriptor: desc)
        } catch {
            throw OpenStarMotionError.pipelineCreationFailed("openstar_transitionFragment: \(error.localizedDescription)")
        }

        self.deviceContext = deviceContext
        self.library = lib
    }

    public func render(
        transition: ClipTransition,
        outgoing: any MTLTexture,
        incoming: any MTLTexture,
        output: any MTLTexture,
        rawProgress: Double,
        commandBuffer: any MTLCommandBuffer,
        evaluator: any EasingEvaluator = PrecisionEasingEvaluator()
    ) throws {
        let clampedRaw = min(max(rawProgress, 0.0), 1.0)
        let eased = evaluator.evaluate(easing: transition.easing, t: clampedRaw)

        var uniforms = ClipTransitionUniforms()
        uniforms.progress = Float(eased)
        uniforms.rawProgress = Float(clampedRaw)
        uniforms.aspectRatio = Float(max(1, output.width)) / Float(max(1, output.height))
        uniforms.feather = 0.06
        uniforms.blurStrength = 0.75

        switch transition.kind {
        case .crossfade:
            uniforms.kind = 0
        case .dipToBlack:
            uniforms.kind = 1
        case .dipToWhite:
            uniforms.kind = 2
        case .directionalWipe(let angleDegrees):
            uniforms.kind = 3
            uniforms.angleRadians = Float(angleDegrees) * (.pi / 180.0)
        case .slidePush(let angleDegrees):
            uniforms.kind = 4
            uniforms.angleRadians = Float(angleDegrees) * (.pi / 180.0)
        case .zoomBlurWhip:
            uniforms.kind = 5
            uniforms.blurStrength = 1.0
        case .spinWhip(let clockwise):
            uniforms.kind = 6
            uniforms.flag = clockwise ? 1 : 0
            uniforms.blurStrength = 0.85
        case .cubeFlip3D(let axis):
            uniforms.kind = 7
            uniforms.flag = (axis == .vertical) ? 1 : 0
        case .flashCut(let color):
            uniforms.kind = 8
            uniforms.flashColor = color.simd4
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw OpenStarMotionError.pipelineCreationFailed("Failed to create MTLRenderCommandEncoder.")
        }
        encoder.setRenderPipelineState(pipelineState)
        encoder.setFragmentSamplerState(deviceContext.linearClampSampler, index: 0)
        encoder.setFragmentTexture(outgoing, index: 0)
        encoder.setFragmentTexture(incoming, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ClipTransitionUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }
}
