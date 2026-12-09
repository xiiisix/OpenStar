@preconcurrency import AVFoundation
import Foundation
import Metal
import Observation
import QuartzCore
import OpenStarAudio
import OpenStarCore
import OpenStarMetal

public enum StudioPlaybackMode: String, Sendable, Equatable, CaseIterable {
    case timeline
    case multiLayer
}

/// Real-time 120fps ProMotion playback & scrubbing clock synchronizing `CADisplayLink`,
/// `AVAudioEngine` preview audio, loop-region clamping, and GPU frame rendering for both
/// Multi-Layer and full Multi-Clip Timeline modes.
@MainActor
@Observable
public final class StudioPlaybackEngine {
    public var mode: StudioPlaybackMode = .multiLayer
    public private(set) var isPlaying: Bool = false
    public var currentTime: MediaTime = .zero
    public var duration: MediaTime = MediaTime(seconds: 4.0)
    public var frameRate: FrameRate = .fps60
    public var playbackRate: Double = 1.0
    public var isLooping: Bool = true
    public var loopRange: MediaTimeRange?
    public var isAudioMuted: Bool = false

    @ObservationIgnored public let renderStack: OpenStarRenderStack
    @ObservationIgnored public let timelineExporter: TimelineCompositionExporter
    @ObservationIgnored public var onPlayheadChanged: ((MediaTime) -> Void)?

    @ObservationIgnored private let resources = PlaybackResourceHolder()
    @ObservationIgnored private var lastTickTimestamp: CFTimeInterval = 0.0
    @ObservationIgnored private var loadedAudioBuffer: StereoAudioBuffer?

    public init(renderStack: OpenStarRenderStack) {
        self.renderStack = renderStack
        self.timelineExporter = TimelineCompositionExporter(renderStack: renderStack)
    }

    deinit {
        resources.teardown()
    }

    /// Loads a pre-mixed `StereoAudioBuffer` for synchronized real-time audio preview.
    public func loadAudioPreview(_ buffer: StereoAudioBuffer?) {
        loadedAudioBuffer = buffer
        if isPlaying {
            stopAudioPreview()
            startAudioPreview(from: currentTime)
        }
    }

    public func play() {
        guard !isPlaying else { return }
        if let loop = loopRange, !loop.isEmpty {
            if currentTime < loop.start || currentTime >= loop.end {
                currentTime = loop.start
            }
        } else if duration > .zero && currentTime >= duration {
            currentTime = .zero
        }

        isPlaying = true
        lastTickTimestamp = CACurrentMediaTime()
        startDisplayLink()
        startAudioPreview(from: currentTime)
    }

    public func pause() {
        guard isPlaying else { return }
        isPlaying = false
        stopDisplayLink()
        stopAudioPreview()
    }

    public func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    public func stop() {
        pause()
        seek(to: loopRange?.start ?? .zero)
    }

    public func seek(to time: MediaTime) {
        let clamped: MediaTime
        if duration > .zero {
            clamped = MediaTime.min(MediaTime.max(.zero, time), duration)
        } else {
            clamped = MediaTime.max(.zero, time)
        }
        currentTime = clamped
        onPlayheadChanged?(clamped)
        if isPlaying {
            stopAudioPreview()
            startAudioPreview(from: clamped)
        }
    }

    public func stepFrame(delta: Int64) {
        pause()
        let next = currentTime.stepping(frames: delta, at: frameRate)
        seek(to: next)
    }

    /// Advances the playhead deterministically by `deltaSeconds` (used by both `CADisplayLink`
    /// and deterministic unit tests), honoring `playbackRate`, `loopRange`, and `isLooping`.
    @discardableResult
    public func advanceClock(deltaSeconds: Double) -> MediaTime {
        guard isPlaying else { return currentTime }
        let safeDelta = Swift.max(0.0, Swift.min(deltaSeconds, 0.25))
        let rate = Swift.max(0.1, Swift.min(playbackRate, 4.0))
        let nextSec = currentTime.seconds + safeDelta * rate

        let boundStart: Double
        let boundEnd: Double
        if let loop = loopRange, !loop.isEmpty {
            boundStart = loop.start.seconds
            boundEnd = loop.end.seconds
        } else {
            boundStart = 0.0
            boundEnd = duration.seconds
        }

        if boundEnd > boundStart {
            if nextSec >= boundEnd {
                if isLooping {
                    let span = boundEnd - boundStart
                    let wrapped = boundStart + (nextSec - boundStart).truncatingRemainder(dividingBy: span)
                    currentTime = MediaTime(seconds: wrapped)
                    stopAudioPreview()
                    startAudioPreview(from: currentTime)
                } else {
                    currentTime = MediaTime(seconds: boundEnd)
                    pause()
                }
            } else {
                currentTime = MediaTime(seconds: nextSec)
            }
        } else {
            currentTime = MediaTime(seconds: nextSec)
        }

        onPlayheadChanged?(currentTime)
        return currentTime
    }

    /// Renders the current playback frame into `targetTexture` according to `mode`
    /// (`.multiLayer` or `.timeline`).
    public func renderCurrentFrame(
        project: OpenStarProject,
        activeComposition: MultiLayerComposition,
        sources: LayerTextureSource = LayerTextureSource(),
        clipFrameProvider: TimelineClipFrameProvider? = nil,
        masterFFT: FFTAnalysisTrack? = nil,
        gyroSample: GyroParallaxSample? = nil,
        into targetTexture: any MTLTexture,
        commandBuffer: any MTLCommandBuffer
    ) throws {
        switch mode {
        case .multiLayer:
            try renderStack.renderCompositionFrame(
                composition: activeComposition,
                canvas: project.canvas,
                at: currentTime,
                sources: sources,
                audioModifiers: project.timeline.audioModifiers,
                masterFFT: masterFFT,
                gyroSample: gyroSample,
                into: targetTexture,
                commandBuffer: commandBuffer
            )
        case .timeline:
            let provider: TimelineClipFrameProvider = clipFrameProvider ?? { _, _ in nil }
            try timelineExporter.renderTimelineFrame(
                in: project.timeline,
                canvas: project.canvas,
                at: currentTime,
                clipFrameProvider: provider,
                into: targetTexture,
                commandBuffer: commandBuffer
            )
        }
    }

    // MARK: - Display Link & Audio Preview Helpers

    private func startDisplayLink() {
        stopDisplayLink()
        let proxy = PlaybackDisplayLinkProxy { [weak self] timestamp in
            guard let self else { return }
            let dt = self.lastTickTimestamp > 0.0 ? (timestamp - self.lastTickTimestamp) : (1.0 / 60.0)
            self.lastTickTimestamp = timestamp
            self.advanceClock(deltaSeconds: dt)
        }
        let link = CADisplayLink(target: proxy, selector: #selector(PlaybackDisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        resources.setDisplayLink(link, proxy: proxy)
    }

    private func stopDisplayLink() {
        resources.clearDisplayLink()
    }

    private func startAudioPreview(from time: MediaTime) {
        guard !isAudioMuted, let mix = loadedAudioBuffer, mix.frameCount > 0, mix.sampleRate > 0 else {
            return
        }
        let startFrame = Swift.max(0, Int((time.seconds * mix.sampleRate).rounded()))
        guard startFrame < mix.frameCount else { return }
        let remaining = mix.frameCount - startFrame

        guard let format = AVAudioFormat(standardFormatWithSampleRate: mix.sampleRate, channels: 2),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(remaining)),
              let ch = pcm.floatChannelData else {
            return
        }
        pcm.frameLength = AVAudioFrameCount(remaining)
        for i in 0..<remaining {
            ch[0][i] = mix.left[startFrame + i]
            ch[1][i] = mix.right[startFrame + i]
        }

        let (engine, node) = resources.ensureAudioNodes(format: format)
        do {
            if !engine.isRunning {
                try engine.start()
            }
            node.stop()
            node.scheduleBuffer(pcm, at: nil, options: [])
            node.play()
        } catch {
            // Audio device unavailable (e.g. headless Simulator without audio route); keep visual clock running
        }
    }

    private func stopAudioPreview() {
        resources.stopAudioNode()
    }
}

private final class PlaybackResourceHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var displayLink: CADisplayLink?
    private var displayLinkProxy: AnyObject?
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?

    func setDisplayLink(_ link: CADisplayLink, proxy: AnyObject) {
        lock.lock()
        displayLink?.invalidate()
        displayLink = link
        displayLinkProxy = proxy
        lock.unlock()
    }

    func clearDisplayLink() {
        lock.lock()
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
        lock.unlock()
    }

    func ensureAudioNodes(format: AVAudioFormat) -> (AVAudioEngine, AVAudioPlayerNode) {
        lock.lock()
        defer { lock.unlock() }
        if let engine = audioEngine, let node = playerNode {
            return (engine, node)
        }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        audioEngine = engine
        playerNode = node
        return (engine, node)
    }

    func stopAudioNode() {
        lock.lock()
        let node = playerNode
        lock.unlock()
        node?.stop()
    }

    func teardown() {
        lock.lock()
        let link = displayLink
        let engine = audioEngine
        displayLink = nil
        displayLinkProxy = nil
        audioEngine = nil
        playerNode = nil
        lock.unlock()
        link?.invalidate()
        engine?.stop()
    }
}

@MainActor
private final class PlaybackDisplayLinkProxy: NSObject {
    private let onTick: (CFTimeInterval) -> Void

    init(onTick: @escaping (CFTimeInterval) -> Void) {
        self.onTick = onTick
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        onTick(link.timestamp)
    }
}
