import Foundation
import simd
import OpenStarCore
@preconcurrency import CoreMotion

/// Normalized attitude sample relative to user's calibrated zero orientation.
public struct GyroParallaxSample: Sendable, Equatable {
    public static let zero = GyroParallaxSample(pitchRadians: 0, rollRadians: 0, yawRadians: 0)

    public var pitchRadians: Double
    public var rollRadians: Double
    public var yawRadians: Double

    public init(pitchRadians: Double, rollRadians: Double, yawRadians: Double) {
        self.pitchRadians = pitchRadians
        self.rollRadians = rollRadians
        self.yawRadians = yawRadians
    }
}

/// Cross-platform pure solver applying live or recorded gyroscope attitude to `EvaluatedTransform3D`.
public enum GyroParallaxSolver {
    public static func smooth(
        previous: GyroParallaxSample,
        current: GyroParallaxSample,
        smoothing: Double
    ) -> GyroParallaxSample {
        let alpha = 1.0 - min(max(smoothing, 0.0), 0.99)
        return GyroParallaxSample(
            pitchRadians: previous.pitchRadians + (current.pitchRadians - previous.pitchRadians) * alpha,
            rollRadians: previous.rollRadians + (current.rollRadians - previous.rollRadians) * alpha,
            yawRadians: previous.yawRadians + (current.yawRadians - previous.yawRadians) * alpha
        )
    }

    public static func apply(
        to evaluated: inout EvaluatedTransform3D,
        link: GyroParallaxLink?,
        sample: GyroParallaxSample?
    ) {
        guard let link, link.isEnabled, let sample else { return }
        let sign: Float = link.invertAxes ? -1.0 : 1.0
        let roll = Float(sample.rollRadians) * sign
        let pitch = Float(sample.pitchRadians) * sign
        let yaw = Float(sample.yawRadians) * sign

        evaluated.position.x += roll * Float(link.xSensitivity)
        evaluated.position.y += pitch * Float(link.ySensitivity)
        evaluated.rotationDegrees.x += pitch * Float(link.tiltPitchSensitivity) * (180.0 / .pi)
        evaluated.rotationDegrees.y += yaw * Float(link.tiltYawSensitivity) * (180.0 / .pi)
    }
}

/// Live 120Hz `CMMotionManager` attitude tracker for iOS ProMotion gyroscope parallax links.
public final class GyroParallaxController: @unchecked Sendable {
    private let motionManager = CMMotionManager()
    private let queue: OperationQueue
    private let lock = NSLock()
    private var referenceAttitude: CMAttitude?
    private var smoothedSample: GyroParallaxSample = .zero
    private var smoothingFactor: Double = 0.2

    public init(smoothing: Double = 0.2) {
        let opQueue = OperationQueue()
        opQueue.name = "org.openstar.gyro.parallax"
        opQueue.maxConcurrentOperationCount = 1
        self.queue = opQueue
        self.smoothingFactor = min(max(smoothing, 0.0), 0.99)
    }

    public var isAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    public var latestSample: GyroParallaxSample {
        lock.lock()
        let copy = smoothedSample
        lock.unlock()
        return copy
    }

    public func recenter() {
        lock.lock()
        referenceAttitude = nil
        smoothedSample = .zero
        lock.unlock()
    }

    public func start(updateHz: Double = 120.0) {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / max(10.0, updateHz)
        motionManager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.processMotion(motion)
        }
    }

    public func stop() {
        motionManager.stopDeviceMotionUpdates()
    }

    private func processMotion(_ motion: CMDeviceMotion) {
        lock.lock()
        defer { lock.unlock() }

        let attitude = motion.attitude
        if referenceAttitude == nil {
            referenceAttitude = attitude.copy() as? CMAttitude
        }
        if let ref = referenceAttitude {
            attitude.multiply(byInverseOf: ref)
        }
        let raw = GyroParallaxSample(
            pitchRadians: attitude.pitch,
            rollRadians: attitude.roll,
            yawRadians: attitude.yaw
        )
        smoothedSample = GyroParallaxSolver.smooth(
            previous: smoothedSample,
            current: raw,
            smoothing: smoothingFactor
        )
    }
}
