import Foundation
import OpenStarAudio
import OpenStarCore

/// Target delivery variant inside a multi-format batch export run.
public enum BatchExportFormat: Sendable, Equatable {
    case video(ExportSettings)
    case animatedGIF(width: Int, fps: Double)
}

/// One queued export job targeting a specific aspect ratio, format, and output filename.
public struct BatchExportJob: Sendable, Identifiable, Equatable {
    public var id: UUID
    public var label: String
    public var aspectRatio: AspectRatioPreset
    public var outputURL: URL
    public var format: BatchExportFormat

    public init(
        id: UUID = UUID(),
        label: String,
        aspectRatio: AspectRatioPreset,
        outputURL: URL,
        format: BatchExportFormat
    ) {
        self.id = id
        self.label = label
        self.aspectRatio = aspectRatio
        self.outputURL = outputURL
        self.format = format
    }
}

/// Completed outcome for a single job inside `BatchExportQueue`.
public struct BatchExportJobOutcome: Sendable, Equatable {
    public var jobID: UUID
    public var label: String
    public var outputURL: URL
    public var fileSizeBytes: Int64
    public var videoReport: ExportOutputReport?

    public init(
        jobID: UUID,
        label: String,
        outputURL: URL,
        fileSizeBytes: Int64,
        videoReport: ExportOutputReport?
    ) {
        self.jobID = jobID
        self.label = label
        self.outputURL = outputURL
        self.fileSizeBytes = fileSizeBytes
        self.videoReport = videoReport
    }
}

/// Aggregate result returned after running a multi-format/multi-aspect batch export.
public struct BatchExportSummary: Sendable, Equatable {
    public var outcomes: [BatchExportJobOutcome]
    public var totalBytesWritten: Int64

    public init(outcomes: [BatchExportJobOutcome]) {
        self.outcomes = outcomes
        self.totalBytesWritten = outcomes.reduce(0) { $0 + $1.fileSizeBytes }
    }
}

/// Orchestrates multi-aspect / multi-format export batches (e.g. TikTok 9:16 + YouTube 16:9 +
/// Square 1:1 + Animated GIF) sequentially on the Metal GPU + FFmpeg 9.0.3 with cancellation
/// and aggregate progress callbacks.
public final class BatchExportQueue: @unchecked Sendable {
    public let exporter: OpenStarVideoExporter

    public init(exporter: OpenStarVideoExporter) {
        self.exporter = exporter
    }

    /// Convenience builder generating a standard multi-platform social delivery batch
    /// (Vertical 9:16 MP4, Square 1:1 MP4, and Animated GIF).
    public static func socialDeliveryJobs(
        outputDirectory: URL,
        baseName: String,
        videoResolution: ExportResolutionPreset = .p1080,
        frameRate: FrameRate = .fps30
    ) -> [BatchExportJob] {
        [
            BatchExportJob(
                label: "Reels / TikTok (9:16)",
                aspectRatio: .portrait9x16,
                outputURL: outputDirectory.appendingPathComponent("\(baseName)_9x16.mp4"),
                format: .video(ExportSettings(resolutionPreset: videoResolution, frameRate: frameRate, codec: .h264, bitrateMbps: 18.0, includeAudio: true))
            ),
            BatchExportJob(
                label: "Feed Square (1:1)",
                aspectRatio: .square1x1,
                outputURL: outputDirectory.appendingPathComponent("\(baseName)_1x1.mp4"),
                format: .video(ExportSettings(resolutionPreset: videoResolution, frameRate: frameRate, codec: .h264, bitrateMbps: 16.0, includeAudio: true))
            ),
            BatchExportJob(
                label: "Preview Loop (GIF)",
                aspectRatio: .square1x1,
                outputURL: outputDirectory.appendingPathComponent("\(baseName)_loop.gif"),
                format: .animatedGIF(width: 240, fps: 12.0)
            )
        ]
    }

    public func runBatch(
        composition: MultiLayerComposition,
        baseCanvas: CanvasSettings,
        jobs: [BatchExportJob],
        audioMix: StereoAudioBuffer? = nil,
        audioModifiers: [AudioReactiveModifier] = [],
        masterFFT: FFTAnalysisTrack? = nil,
        progress: (@Sendable (_ completedJobs: Int, _ totalJobs: Int, _ overallProgress: Double) -> Void)? = nil
    ) async throws -> BatchExportSummary {
        guard !jobs.isEmpty else {
            return BatchExportSummary(outcomes: [])
        }

        let total = jobs.count
        var outcomes: [BatchExportJobOutcome] = []
        outcomes.reserveCapacity(total)

        for (index, job) in jobs.enumerated() {
            try Task.checkCancellation()

            var jobCanvas = baseCanvas
            jobCanvas.aspectRatio = job.aspectRatio
            if case .video(let settings) = job.format, settings.resolutionPreset == .custom {
                // Keep custom dimensions aligned with the job's requested aspect ratio
                let shortEdge = Swift.min(baseCanvas.resolution.width, baseCanvas.resolution.height)
                jobCanvas.resolution = job.aspectRatio.resolvedPixelSize(shortEdge: Swift.max(64, shortEdge))
            }

            let baseFrac = Double(index) / Double(total)
            let spanFrac = 1.0 / Double(total)

            switch job.format {
            case .video(let settings):
                let report = try await exporter.exportComposition(
                    composition,
                    canvas: jobCanvas,
                    settings: settings,
                    to: job.outputURL,
                    audioMix: audioMix,
                    audioModifiers: audioModifiers,
                    masterFFT: masterFFT,
                    progress: { p in
                        progress?(index, total, baseFrac + p * spanFrac)
                    }
                )
                outcomes.append(BatchExportJobOutcome(
                    jobID: job.id,
                    label: job.label,
                    outputURL: job.outputURL,
                    fileSizeBytes: report.fileSizeBytes,
                    videoReport: report
                ))

            case .animatedGIF(let width, let fps):
                let gifURL = try await exporter.exportAnimatedGIF(
                    composition,
                    canvas: jobCanvas,
                    to: job.outputURL,
                    width: width,
                    fps: fps,
                    progress: { p in
                        progress?(index, total, baseFrac + p * spanFrac)
                    }
                )
                let attrs = try FileManager.default.attributesOfItem(atPath: gifURL.path)
                let bytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                outcomes.append(BatchExportJobOutcome(
                    jobID: job.id,
                    label: job.label,
                    outputURL: gifURL,
                    fileSizeBytes: bytes,
                    videoReport: nil
                ))
            }

            progress?(index + 1, total, Double(index + 1) / Double(total))
        }

        return BatchExportSummary(outcomes: outcomes)
    }
}
