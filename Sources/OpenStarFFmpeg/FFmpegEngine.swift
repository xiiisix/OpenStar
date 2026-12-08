import Foundation
@preconcurrency import ffmpegkit

/// Result of a single FFmpeg / FFprobe invocation.
public struct FFmpegExecutionResult: Sendable, Equatable {
    public var returnCode: Int32
    public var output: String
    public var durationMilliseconds: Int64

    public var succeeded: Bool { returnCode == 0 }

    public init(returnCode: Int32, output: String, durationMilliseconds: Int64) {
        self.returnCode = returnCode
        self.output = output
        self.durationMilliseconds = durationMilliseconds
    }
}

/// Swift 6 concurrency-safe facade over the bundled FFmpeg 6 (FFmpegKit) runtime.
///
/// FFmpeg's CLI entry points use process-global state, so FFmpegKit serializes executions internally;
/// this facade runs each invocation off the cooperative thread pool and returns Sendable values.
public enum FFmpegEngine {
    /// `true` when the native FFmpeg frameworks are loaded and `ffmpeg_execute` / `ffprobe_execute` resolve.
    public static var isLinked: Bool {
        FFmpegKitConfig.isNativeFFmpegLinked()
    }

    /// FFmpeg library version string (e.g. `"6.0"`), or `"unknown"` when not linked.
    public static var ffmpegVersion: String {
        FFmpegKitConfig.getFFmpegVersion()
    }

    /// Runs `ffmpeg` with the given arguments (program name excluded).
    public static func run(_ arguments: [String]) async throws -> FFmpegExecutionResult {
        guard isLinked else { throw FFmpegError.notLinked }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let session = FFmpegKit.executeWithArguments(arguments)
                continuation.resume(returning: makeResult(session))
            }
        }
    }

    /// Runs `ffmpeg` and throws `FFmpegError.executionFailed` on a non-zero exit code.
    @discardableResult
    public static func runChecked(_ arguments: [String]) async throws -> FFmpegExecutionResult {
        let result = try await run(arguments)
        guard result.succeeded else {
            throw FFmpegError.executionFailed(returnCode: result.returnCode, log: String(result.output.suffix(4_000)))
        }
        return result
    }

    /// Runs `ffprobe` with the given arguments (program name excluded).
    public static func runProbe(_ arguments: [String]) async throws -> FFmpegExecutionResult {
        guard isLinked else { throw FFmpegError.notLinked }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let session = FFprobeKit.executeWithArguments(arguments)
                continuation.resume(returning: makeResult(session))
            }
        }
    }

    /// Probes a media file and returns parsed stream / container information.
    public static func probe(_ url: URL) async throws -> MediaProbeInfo {
        let result = try await runProbe([
            "-v", "error",
            "-hide_banner",
            "-print_format", "json",
            "-show_format",
            "-show_streams",
            url.path(percentEncoded: false)
        ])
        guard result.succeeded else {
            throw FFmpegError.executionFailed(returnCode: result.returnCode, log: String(result.output.suffix(4_000)))
        }
        return try MediaProbeInfo.parse(ffprobeJSON: result.output)
    }

    private static func makeResult(_ session: AbstractSession) -> FFmpegExecutionResult {
        FFmpegExecutionResult(
            returnCode: session.getReturnCode()?.getValue() ?? -1,
            output: session.getOutput(),
            durationMilliseconds: session.getDuration()
        )
    }
}
