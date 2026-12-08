import Foundation
import CoreImage
import CoreGraphics
import UIKit
@preconcurrency import AVFoundation

/// Detects and decodes `OSQR1` presets from still images (`CIImage`, `CGImage`, or PNG/JPEG `Data`).
public enum QRImageScanner {
    public static func scanRawStrings(in ciImage: CIImage) -> [String] {
        let context = CIContext()
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: context,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else {
            return []
        }
        let features = detector.features(in: ciImage)
        return features.compactMap { feature in
            (feature as? CIQRCodeFeature)?.messageString
        }
    }

    public static func scan(ciImage: CIImage) throws -> [OpenStarQRPreset] {
        let strings = scanRawStrings(in: ciImage)
        var presets: [OpenStarQRPreset] = []
        var lastError: OpenStarQRError?

        for message in strings where message.hasPrefix(OpenStarQRConstants.prefix) {
            do {
                presets.append(try QRCodeCodec.decode(message))
            } catch let error as OpenStarQRError {
                lastError = error
            }
        }

        if presets.isEmpty, let error = lastError {
            throw error
        }
        return presets
    }

    public static func scan(cgImage: CGImage) throws -> [OpenStarQRPreset] {
        try scan(ciImage: CIImage(cgImage: cgImage))
    }

    public static func scan(imageData: Data) throws -> [OpenStarQRPreset] {
        guard let ciImage = CIImage(data: imageData) else {
            throw OpenStarQRError.qrDecodingFailed("Image data could not be parsed.")
        }
        return try scan(ciImage: ciImage)
    }

    public static func scan(uiImage: UIImage) throws -> [OpenStarQRPreset] {
        guard let ciImage = uiImage.ciImage ?? CIImage(image: uiImage) else {
            throw OpenStarQRError.qrDecodingFailed("UIImage has no backing CIImage or CGImage.")
        }
        return try scan(ciImage: ciImage)
    }
}

/// Live iOS camera QR metadata scanner streaming decoded `OpenStarQRPreset` values
/// for instant community preset imports.
public final class QRLiveCameraScanner: @unchecked Sendable {
    public let captureSession: AVCaptureSession
    private let metadataQueue = DispatchQueue(label: "org.openstar.qr.camera")
    private let delegateCoordinator: MetadataCoordinator

    public init() {
        self.captureSession = AVCaptureSession()
        self.delegateCoordinator = MetadataCoordinator()
    }

    public func startScanning(debounceInterval: TimeInterval = 1.5) throws -> AsyncStream<OpenStarQRPreset> {
        let stream = AsyncStream<OpenStarQRPreset> { continuation in
            delegateCoordinator.configure(debounceInterval: debounceInterval, continuation: continuation)
            continuation.onTermination = { [weak self] _ in
                self?.stopScanning()
            }
        }

        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }

        guard let camera = AVCaptureDevice.default(for: .video) else {
            throw OpenStarQRError.qrDecodingFailed("No video camera device available.")
        }
        let input = try AVCaptureDeviceInput(device: camera)
        if captureSession.canAddInput(input) {
            captureSession.addInput(input)
        }

        let output = AVCaptureMetadataOutput()
        if captureSession.canAddOutput(output) {
            captureSession.addOutput(output)
            output.setMetadataObjectsDelegate(delegateCoordinator, queue: metadataQueue)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }
        }

        let session = captureSession
        metadataQueue.async {
            if !session.isRunning {
                session.startRunning()
            }
        }
        return stream
    }

    public func stopScanning() {
        let session = captureSession
        metadataQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    private final class MetadataCoordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: AsyncStream<OpenStarQRPreset>.Continuation?
        private var debounceInterval: TimeInterval = 1.5
        private var lastMessage: String?
        private var lastTimestamp: Date = .distantPast

        func configure(
            debounceInterval: TimeInterval,
            continuation: AsyncStream<OpenStarQRPreset>.Continuation
        ) {
            lock.lock()
            self.debounceInterval = debounceInterval
            self.continuation = continuation
            lock.unlock()
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            for object in metadataObjects {
                guard let qr = object as? AVMetadataMachineReadableCodeObject,
                      let stringValue = qr.stringValue,
                      stringValue.hasPrefix(OpenStarQRConstants.prefix) else {
                    continue
                }

                let now = Date()
                lock.lock()
                let isDuplicate = (stringValue == lastMessage) && (now.timeIntervalSince(lastTimestamp) < debounceInterval)
                if !isDuplicate {
                    lastMessage = stringValue
                    lastTimestamp = now
                }
                let activeContinuation = continuation
                lock.unlock()

                guard !isDuplicate else { continue }
                if let preset = try? QRCodeCodec.decode(stringValue) {
                    activeContinuation?.yield(preset)
                }
            }
        }
    }
}
