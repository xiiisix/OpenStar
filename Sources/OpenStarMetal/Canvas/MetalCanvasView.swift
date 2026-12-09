import Foundation
import Metal
import MetalKit
import UIKit
import SwiftUI
import OpenStarCore

/// ProMotion 120fps low-latency Metal viewport with simultaneous 2-finger pinch/twist/drag
/// gestures, anchor-point crosshair overlay, snap guides, and haptic detents.
@MainActor
public final class OpenStarMetalCanvasView: UIView, MTKViewDelegate, UIGestureRecognizerDelegate {
    public let mtkView: MTKView
    public let deviceContext: MetalDeviceContext
    public let compositorEngine: MetalCompositorEngine

    public var composition: MultiLayerComposition = MultiLayerComposition()
    public var canvasSettings: CanvasSettings = CanvasSettings()
    public var currentTime: MediaTime = .zero
    public var layerTextureSource: LayerTextureSource = LayerTextureSource()
    public var gyroController: GyroParallaxController?
    public var selectedLayerID: LayerID?
    public var isAnchorDragMode: Bool = false
    public var onTransformGestureUpdate: ((LayerID, CanvasGestureUpdate) -> Void)?
    /// Optional custom render hook overriding default Multi-Layer composition drawing
    /// (e.g., for full multi-clip Timeline preview via `StudioPlaybackEngine`).
    public var customFrameRenderer: ((any MTLTexture, any MTLCommandBuffer) throws -> Void)?

    private var gestureEngine = CanvasGestureEngine()
    private let snapFeedbackGenerator = UIImpactFeedbackGenerator(style: .light)
    private let guidesLayer = CAShapeLayer()
    private let anchorCrosshairLayer = CAShapeLayer()
    private var activeGuides: [SnapGuideLine] = []

    public init(
        frame: CGRect = .zero,
        deviceContext: MetalDeviceContext,
        effectRenderHook: (any EffectRenderHook)? = nil,
        maskRenderHook: (any MaskAndMatteRenderHook)? = nil,
        overlayRenderHook: (any OverlayLayerRenderHook)? = nil
    ) {
        self.deviceContext = deviceContext
        self.compositorEngine = MetalCompositorEngine(
            context: deviceContext,
            effectRenderHook: effectRenderHook,
            maskRenderHook: maskRenderHook,
            overlayRenderHook: overlayRenderHook
        )
        self.mtkView = MTKView(frame: frame, device: deviceContext.device)
        super.init(frame: frame)
        configureMetalView()
        configureOverlays()
        configureGestures()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        mtkView.frame = bounds
        guidesLayer.frame = bounds
        anchorCrosshairLayer.frame = bounds
        updateOverlayPaths()
    }

    // MARK: - MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let commandBuffer = deviceContext.commandQueue.makeCommandBuffer() else {
            return
        }

        let gyroSample = gyroController?.latestSample
        do {
            if let customRenderer = customFrameRenderer {
                try customRenderer(drawable.texture, commandBuffer)
            } else {
                try compositorEngine.render(
                    composition: composition,
                    canvas: canvasSettings,
                    at: currentTime,
                    sources: layerTextureSource,
                    gyroSample: gyroSample,
                    targetTexture: drawable.texture,
                    commandBuffer: commandBuffer
                )
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
        } catch {
            commandBuffer.commit()
        }
    }

    // MARK: - Gesture Handling

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            beginSelectedLayerGesture()
        case .changed:
            let trans = recognizer.translation(in: self)
            recognizer.setTranslation(.zero, in: self)
            let halfW = max(1.0, bounds.width * 0.5)
            let halfH = max(1.0, bounds.height * 0.5)
            let norm = Vector2D(x: Double(trans.x / halfW), y: Double(-trans.y / halfH))
            applyGestureDelta(translation: norm, scale: 1.0, rotationDegrees: 0.0)
        case .ended, .cancelled, .failed:
            endSelectedLayerGesture()
        default:
            break
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            beginSelectedLayerGesture()
        case .changed:
            let factor = Double(recognizer.scale)
            recognizer.scale = 1.0
            applyGestureDelta(translation: .zero, scale: factor, rotationDegrees: 0.0)
        case .ended, .cancelled, .failed:
            endSelectedLayerGesture()
        default:
            break
        }
    }

    @objc private func handleRotation(_ recognizer: UIRotationGestureRecognizer) {
        switch recognizer.state {
        case .began:
            beginSelectedLayerGesture()
        case .changed:
            let deltaDeg = Double(-recognizer.rotation) * (180.0 / .pi)
            recognizer.rotation = 0.0
            applyGestureDelta(translation: .zero, scale: 1.0, rotationDegrees: deltaDeg)
        case .ended, .cancelled, .failed:
            endSelectedLayerGesture()
        default:
            break
        }
    }

    // MARK: - Private Setup & Overlay Rendering

    private func configureMetalView() {
        mtkView.delegate = self
        mtkView.colorPixelFormat = deviceContext.colorPixelFormat
        mtkView.preferredFramesPerSecond = 120
        mtkView.framebufferOnly = false
        mtkView.enableSetNeedsDisplay = false
        mtkView.isPaused = false
        mtkView.layer.isOpaque = false
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        addSubview(mtkView)
    }

    private func configureOverlays() {
        guidesLayer.strokeColor = UIColor.systemCyan.withAlphaComponent(0.85).cgColor
        guidesLayer.fillColor = UIColor.clear.cgColor
        guidesLayer.lineWidth = 1.25
        guidesLayer.lineDashPattern = [6, 4]
        layer.addSublayer(guidesLayer)

        anchorCrosshairLayer.strokeColor = UIColor.systemYellow.cgColor
        anchorCrosshairLayer.fillColor = UIColor.clear.cgColor
        anchorCrosshairLayer.lineWidth = 1.5
        layer.addSublayer(anchorCrosshairLayer)
    }

    private func configureGestures() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.delegate = self

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self

        let rotation = UIRotationGestureRecognizer(target: self, action: #selector(handleRotation(_:)))
        rotation.delegate = self

        addGestureRecognizer(pan)
        addGestureRecognizer(pinch)
        addGestureRecognizer(rotation)
    }

    private func beginSelectedLayerGesture() {
        guard let layerID = selectedLayerID,
              let targetLayer = composition.layer(id: layerID) else {
            return
        }
        snapFeedbackGenerator.prepare()
        let evaluated = TransformMath3D.evaluateLayer(
            targetLayer,
            at: currentTime,
            gyroSample: nil,
            evaluator: compositorEngine.evaluator
        )
        let state = GestureTransformState(
            positionX: Double(evaluated.position.x),
            positionY: Double(evaluated.position.y),
            scaleX: Double(evaluated.scale.x),
            scaleY: Double(evaluated.scale.y),
            scaleLinked: targetLayer.transform.scaleLinked,
            rotationZDegrees: Double(evaluated.rotationDegrees.z),
            anchorPoint: NormalizedPoint(
                x: Double(evaluated.anchorPoint.x),
                y: Double(evaluated.anchorPoint.y)
            )
        )
        gestureEngine.beginGesture(initial: state)
    }

    private func applyGestureDelta(translation: Vector2D, scale: Double, rotationDegrees: Double) {
        guard let layerID = selectedLayerID else { return }
        let update = gestureEngine.updateSimultaneousGesture(
            translationNormalized: translation,
            scaleFactor: scale,
            rotationDeltaDegrees: rotationDegrees,
            isAnchorDragMode: isAnchorDragMode
        )

        activeGuides = update.activeGuides
        if !update.newDetentEvents.isEmpty {
            snapFeedbackGenerator.impactOccurred()
            snapFeedbackGenerator.prepare()
        }
        updateOverlayPaths()
        onTransformGestureUpdate?(layerID, update)
    }

    private func endSelectedLayerGesture() {
        gestureEngine.endGesture()
        activeGuides = []
        updateOverlayPaths()
    }

    private func updateOverlayPaths() {
        let guidePath = UIBezierPath()
        for guide in activeGuides {
            switch guide {
            case .verticalCenter:
                let x = bounds.midX
                guidePath.move(to: CGPoint(x: x, y: 0))
                guidePath.addLine(to: CGPoint(x: x, y: bounds.height))
            case .horizontalCenter:
                let y = bounds.midY
                guidePath.move(to: CGPoint(x: 0, y: y))
                guidePath.addLine(to: CGPoint(x: bounds.width, y: y))
            case .verticalEdge(let nx):
                let x = (CGFloat(nx) * 0.5 + 0.5) * bounds.width
                guidePath.move(to: CGPoint(x: x, y: 0))
                guidePath.addLine(to: CGPoint(x: x, y: bounds.height))
            case .horizontalEdge(let ny):
                let y = (0.5 - CGFloat(ny) * 0.5) * bounds.height
                guidePath.move(to: CGPoint(x: 0, y: y))
                guidePath.addLine(to: CGPoint(x: bounds.width, y: y))
            case .angleLock:
                break
            }
        }
        guidesLayer.path = guidePath.cgPath

        guard let layerID = selectedLayerID,
              let layerModel = composition.layer(id: layerID) else {
            anchorCrosshairLayer.path = nil
            return
        }
        let anchor = compositorEngine.evaluator.evaluate(layerModel.transform.anchorPoint, at: currentTime)
        let cx = CGFloat(anchor.x) * bounds.width
        let cy = CGFloat(anchor.y) * bounds.height
        let cross = UIBezierPath(ovalIn: CGRect(x: cx - 7, y: cy - 7, width: 14, height: 14))
        cross.move(to: CGPoint(x: cx - 12, y: cy))
        cross.addLine(to: CGPoint(x: cx + 12, y: cy))
        cross.move(to: CGPoint(x: cx, y: cy - 12))
        cross.addLine(to: CGPoint(x: cx, y: cy + 12))
        anchorCrosshairLayer.path = cross.cgPath
    }
}

/// SwiftUI bridge hosting `OpenStarMetalCanvasView`.
public struct MetalCanvasRepresentable: UIViewRepresentable {
    public var deviceContext: MetalDeviceContext
    public var composition: MultiLayerComposition
    public var canvasSettings: CanvasSettings
    public var currentTime: MediaTime
    public var layerTextureSource: LayerTextureSource
    public var gyroController: GyroParallaxController?
    public var selectedLayerID: LayerID?
    public var isAnchorDragMode: Bool
    public var effectRenderHook: (any EffectRenderHook)?
    public var maskRenderHook: (any MaskAndMatteRenderHook)?
    public var overlayRenderHook: (any OverlayLayerRenderHook)?
    public var customFrameRenderer: ((any MTLTexture, any MTLCommandBuffer) throws -> Void)?
    public var onTransformGestureUpdate: ((LayerID, CanvasGestureUpdate) -> Void)?

    public init(
        deviceContext: MetalDeviceContext,
        composition: MultiLayerComposition,
        canvasSettings: CanvasSettings,
        currentTime: MediaTime,
        layerTextureSource: LayerTextureSource,
        gyroController: GyroParallaxController? = nil,
        selectedLayerID: LayerID? = nil,
        isAnchorDragMode: Bool = false,
        effectRenderHook: (any EffectRenderHook)? = nil,
        maskRenderHook: (any MaskAndMatteRenderHook)? = nil,
        overlayRenderHook: (any OverlayLayerRenderHook)? = nil,
        customFrameRenderer: ((any MTLTexture, any MTLCommandBuffer) throws -> Void)? = nil,
        onTransformGestureUpdate: ((LayerID, CanvasGestureUpdate) -> Void)? = nil
    ) {
        self.deviceContext = deviceContext
        self.composition = composition
        self.canvasSettings = canvasSettings
        self.currentTime = currentTime
        self.layerTextureSource = layerTextureSource
        self.gyroController = gyroController
        self.selectedLayerID = selectedLayerID
        self.isAnchorDragMode = isAnchorDragMode
        self.effectRenderHook = effectRenderHook
        self.maskRenderHook = maskRenderHook
        self.overlayRenderHook = overlayRenderHook
        self.customFrameRenderer = customFrameRenderer
        self.onTransformGestureUpdate = onTransformGestureUpdate
    }

    public func makeUIView(context: Context) -> OpenStarMetalCanvasView {
        let view = OpenStarMetalCanvasView(
            deviceContext: deviceContext,
            effectRenderHook: effectRenderHook,
            maskRenderHook: maskRenderHook,
            overlayRenderHook: overlayRenderHook
        )
        updateViewState(view)
        return view
    }

    public func updateUIView(_ uiView: OpenStarMetalCanvasView, context: Context) {
        updateViewState(uiView)
    }

    private func updateViewState(_ view: OpenStarMetalCanvasView) {
        view.composition = composition
        view.canvasSettings = canvasSettings
        view.currentTime = currentTime
        view.layerTextureSource = layerTextureSource
        view.gyroController = gyroController
        view.selectedLayerID = selectedLayerID
        view.isAnchorDragMode = isAnchorDragMode
        view.customFrameRenderer = customFrameRenderer
        view.onTransformGestureUpdate = onTransformGestureUpdate
    }
}
