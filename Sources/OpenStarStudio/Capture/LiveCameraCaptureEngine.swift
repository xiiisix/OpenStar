@preconcurrency import AVFoundation
@preconcurrency import CoreVideo
import Foundation
import Metal
import OpenStarCore
import OpenStarMetal
import OpenStarQR

/// Pure, testable state snapshot of OpenStar's Live FX & Stop-Motion Camera studio.
public struct CameraStudioSnapshot: Sendable, Equatable {
    public var isSessionRunning: Bool
    public var isRecording: Bool
    public var activeCountdownRemaining: Int
    public var stopMotionFrameCount: Int
    public var recordedDurationSeconds: Double
    public var settings: CameraCaptureSettings
    public var lastScannedPresetName: String?

    public init(
        isSessionRunning: Bool = false,
        isRecording: Bool = false,
        activeCountdownRemaining: Int = 0,
        stopMotionFrameCount: Int = 0,
        recordedDurationSeconds: Double = 0.0,
        settings: CameraCaptureSettings = CameraCaptureSettings(),
        lastScannedPresetName: String? = nil
    ) {
        self.isSessionRunning = isSessionRunning
        self.isRecording = isRecording
        self.activeCountdownRemaining = activeCountdownRemaining
        self.stopMotionFrameCount = stopMotionFrameCount
        self.recordedDurationSeconds = recordedDurationSeconds
        self.settings = settings
        self.lastScannedPresetName = lastScannedPresetName
    }
}

/// Manages Stop-Motion frame counts, target section auto-stop checks, countdown calculation,
/// and playback-speed-adjusted audio rate for Video Star's hands-free recording studio.
public struct StopMotionAndSpeedController: Sendable, Equatable {
    public var settings: CameraCaptureSettings
    public var sectionLimitDuration: MediaTime?
    public private(set) var capturedStopMotionFrames: Int
    public private(set) var elapsedCaptureSeconds: Double

    public init(
        settings: CameraCaptureSettings = CameraCaptureSettings(),
        sectionLimitDuration: MediaTime? = nil
    ) {
        self.settings = settings
        self.sectionLimitDuration = sectionLimitDuration
        self.capturedStopMotionFrames = 0
        self.elapsedCaptureSeconds = 0.0
    }

    /// Audio playback rate required while shooting so lip-sync matches final speed preset
    /// (e.g., shooting at `0.5x` slow-mo plays backing track at `2.0x`, `2x` fast-mo plays at `0.5x`).
    public var recordingGuideAudioRate: Double {
        let speed = settings.speedPreset.rawValue
        guard speed > 0.0 else { return 1.0 }
        return 1.0 / speed
    }

    public mutating func recordStopMotionFrame(at frameRate: FrameRate) {
        capturedStopMotionFrames += 1
        elapsedCaptureSeconds = Double(capturedStopMotionFrames) / frameRate.framesPerSecond
    }

    @discardableResult
    public mutating func undoLastStopMotionFrame(at frameRate: FrameRate) -> Bool {
        guard capturedStopMotionFrames > 0 else { return false }
        capturedStopMotionFrames -= 1
        elapsedCaptureSeconds = Double(capturedStopMotionFrames) / frameRate.framesPerSecond
        return true
    }

    public mutating func advanceContinuousCapture(byDeltaSeconds dt: Double) -> Bool {
        elapsedCaptureSeconds += max(0.0, dt) * settings.speedPreset.rawValue
        guard settings.autoStopAtSectionEnd, let limit = sectionLimitDuration else {
            return false
        }
        return elapsedCaptureSeconds >= limit.seconds
    }

    public mutating func resetTake() {
        capturedStopMotionFrames = 0
        elapsedCaptureSeconds = 0.0
    }
}

/// Live `AVCaptureSession` controller powering multi-lens selection, live Metal shader preview,
/// Stop-Motion onion-skin capture, and real-time `OSQR1` QR preset scanning.
public final class LiveCameraCaptureEngine: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack
    public let captureSession: AVCaptureSession

    private let sessionQueue = DispatchQueue(label: "org.openstar.camera.session", qos: .userInitiated)
    private let videoOutputQueue = DispatchQueue(label: "org.openstar.camera.video", qos: .userInteractive)
    private let lock = NSLock()

    private var settings: CameraCaptureSettings
    private var delegateProxy: CameraDelegateProxy?
    private var lastOnionSkinTexture: (any MTLTexture)?
    private var onLiveFrame: (@Sendable (any MTLTexture, (any MTLTexture)?) -> Void)?
    private var onScannedPreset: (@Sendable (OpenStarQRPreset) -> Void)?

    public init(
        renderStack: OpenStarRenderStack,
        initialSettings: CameraCaptureSettings = CameraCaptureSettings()
    ) {
        self.renderStack = renderStack
        self.captureSession = AVCaptureSession()
        self.settings = initialSettings
    }

    public func currentSettings() -> CameraCaptureSettings {
        lock.lock()
        defer { lock.unlock() }
        return settings
    }

    public func updateSettings(_ updated: CameraCaptureSettings) {
        lock.lock()
        settings = updated
        lock.unlock()
    }

    /// Resolves the physical `AVCaptureDevice` matching `CameraLensOption` (returns `nil` on Simulator).
    public static func discoverDevice(for lens: CameraLensOption) -> AVCaptureDevice? {
        let deviceTypes: [AVCaptureDevice.DeviceType]
        let position: AVCaptureDevice.Position
        switch lens {
        case .ultraWide:
            deviceTypes = [.builtInUltraWideCamera, .builtInWideAngleCamera]
            position = .back
        case .wide:
            deviceTypes = [.builtInWideAngleCamera]
            position = .back
        case .telephoto:
            deviceTypes = [.builtInTelephotoCamera, .builtInWideAngleCamera]
            position = .back
        case .frontTrueDepth:
            deviceTypes = [.builtInTrueDepthCamera, .builtInWideAngleCamera]
            position = .front
        }
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: position
        )
        return discovery.devices.first
    }

    /// Configures `AVCaptureSession` for 60fps BGRA video frames + native QR code metadata detection.
    public func configureSession(
        onLiveFrame: (@Sendable (any MTLTexture, (any MTLTexture)?) -> Void)? = nil,
        onScannedPreset: (@Sendable (OpenStarQRPreset) -> Void)? = nil
    ) throws {
        let activeSettings = currentSettings()
        guard let device = Self.discoverDevice(for: activeSettings.preferredLens) else {
            throw OpenStarStudioError.cameraUnavailable(activeSettings.preferredLens)
        }

        lock.lock()
        self.onLiveFrame = onLiveFrame
        self.onScannedPreset = onScannedPreset
        lock.unlock()

        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }

        captureSession.sessionPreset = .hd1920x1080
        for existing in captureSession.inputs { captureSession.removeInput(existing) }
        for existing in captureSession.outputs { captureSession.removeOutput(existing) }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            throw OpenStarStudioError.cameraConfigurationFailed(error.localizedDescription)
        }
        guard captureSession.canAddInput(input) else {
            throw OpenStarStudioError.cameraConfigurationFailed("Unable to add camera device input.")
        }
        captureSession.addInput(input)

        let proxy = CameraDelegateProxy { [weak self] sampleBuffer in
            self?.handleVideoSampleBuffer(sampleBuffer)
        } onQRString: { [weak self] payload in
            self?.handleScannedQRString(payload)
        }
        self.delegateProxy = proxy

        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.setSampleBufferDelegate(proxy, queue: videoOutputQueue)
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
        }

        let metadataOutput = AVCaptureMetadataOutput()
        if captureSession.canAddOutput(metadataOutput) {
            captureSession.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(proxy, queue: videoOutputQueue)
            if metadataOutput.availableMetadataObjectTypes.contains(.qr) {
                metadataOutput.metadataObjectTypes = [.qr]
            }
        }
    }

    public func startRunning() {
        let session = captureSession
        sessionQueue.async {
            if !session.isRunning {
                session.startRunning()
            }
        }
    }

    public func stopRunning() {
        let session = captureSession
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    /// Processes a single incoming camera `CVPixelBuffer` through any active `liveEffectChain`
    /// on the Metal GPU, returning the processed output `MTLTexture`.
    public func processLivePixelBuffer(
        _ pixelBuffer: CVPixelBuffer,
        at time: MediaTime
    ) throws -> any MTLTexture {
        let zeroCopy = try renderStack.textureCache.makeTexture(from: pixelBuffer, pixelFormat: .bgra8Unorm)
        let activeFX = currentSettings().liveEffectChain.filter(\.isEnabled)
        guard !activeFX.isEmpty else {
            return zeroCopy.texture
        }

        let width = zeroCopy.texture.width
        let height = zeroCopy.texture.height
        let outA = try renderStack.textureCache.makeRenderTarget(width: width, height: height, pixelFormat: .bgra8Unorm)
        let outB = try renderStack.textureCache.makeRenderTarget(width: width, height: height, pixelFormat: .bgra8Unorm)

        guard let cmd = renderStack.deviceContext.commandQueue.makeCommandBuffer() else {
            throw OpenStarMetalError.commandQueueCreationFailed
        }

        var currentInput: any MTLTexture = zeroCopy.texture
        var currentOutput: any MTLTexture = outA
        var altOutput: any MTLTexture = outB

        for fx in activeFX {
            try renderStack.effectPipeline.apply(
                effect: fx,
                input: currentInput,
                output: currentOutput,
                time: time,
                commandBuffer: cmd,
                auxiliaryTextures: [:]
            )
            currentInput = currentOutput
            swap(&currentOutput, &altOutput)
        }

        cmd.commit()
        cmd.waitUntilCompleted()
        return currentInput
    }

    /// Decodes a scanned QR string using `QRCodeCodec` and forwards valid `OpenStarQRPreset`s.
    @discardableResult
    public func decodeAndDispatchQRString(_ qrString: String) -> OpenStarQRPreset? {
        guard let preset = try? QRCodeCodec.decode(qrString) else {
            return nil
        }
        lock.lock()
        let callback = onScannedPreset
        lock.unlock()
        callback?(preset)
        return preset
    }

    /// Captures the latest frame texture as the Stop-Motion onion-skin overlay reference.
    public func captureOnionSkinReference(_ texture: any MTLTexture) {
        lock.lock()
        lastOnionSkinTexture = texture
        lock.unlock()
    }

    private func handleVideoSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let time = MediaTime(pts)
        guard let rendered = try? processLivePixelBuffer(pixelBuffer, at: time) else { return }

        lock.lock()
        let callback = onLiveFrame
        let onion = settings.stopMotionEnabled ? lastOnionSkinTexture : nil
        lock.unlock()
        callback?(rendered, onion)
    }

    private func handleScannedQRString(_ payload: String) {
        _ = decodeAndDispatchQRString(payload)
    }
}

private final class CameraDelegateProxy: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    private let onSampleBuffer: @Sendable (CMSampleBuffer) -> Void
    private let onQRString: @Sendable (String) -> Void

    init(
        onSampleBuffer: @escaping @Sendable (CMSampleBuffer) -> Void,
        onQRString: @escaping @Sendable (String) -> Void
    ) {
        self.onSampleBuffer = onSampleBuffer
        self.onQRString = onQRString
        super.init()
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        onSampleBuffer(sampleBuffer)
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        for obj in metadataObjects {
            if let readable = obj as? AVMetadataMachineReadableCodeObject,
               let text = readable.stringValue,
               text.hasPrefix(OpenStarQRConstants.prefix) {
                onQRString(text)
                break
            }
        }
    }
}
