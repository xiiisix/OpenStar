import Darwin
import Foundation
import COpenStarFFmpegBridge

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

/// Swift 6 concurrency-safe facade over the bundled FFmpeg 9.0.3 (LGPL-3.0) XCFramework runtime.
public enum FFmpegEngine {
    /// `true` when the native FFmpeg framework is linked and reports a valid version string.
    public static var isLinked: Bool {
        let ver = ffmpegVersion
        return !ver.isEmpty && ver != "unknown"
    }

    /// Bundled FFmpeg library version string (e.g. `"9.0.3"`), or `"unknown"` if unavailable.
    public static var ffmpegVersion: String {
        guard let ptr = os_ffmpeg_copy_version() else {
            return "unknown"
        }
        defer { os_ffmpeg_free_string(ptr) }
        let version = String(cString: ptr)
        return version.isEmpty ? "unknown" : version
    }

    /// Runs `ffmpeg` with the given arguments (program name excluded).
    public static func run(_ arguments: [String]) async throws -> FFmpegExecutionResult {
        guard isLinked else { throw FFmpegError.notLinked }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = executeSync(isProbe: false, arguments: arguments)
                continuation.resume(returning: result)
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
                let result = executeSync(isProbe: true, arguments: arguments)
                continuation.resume(returning: result)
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

    private static func executeSync(isProbe: Bool, arguments: [String]) -> FFmpegExecutionResult {
        let cStrings = arguments.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }

        let pointers: [UnsafePointer<CChar>?] = cStrings.map { ptr in
            ptr.map { UnsafePointer($0) }
        }

        let raw: OpenStarFFmpegRawResult = pointers.withUnsafeBufferPointer { buffer in
            if isProbe {
                return os_ffprobe_execute_argv(Int32(buffer.count), buffer.baseAddress)
            } else {
                return os_ffmpeg_execute_argv(Int32(buffer.count), buffer.baseAddress)
            }
        }

        let outputString: String
        if let outPtr = raw.output {
            outputString = String(cString: outPtr)
            os_ffmpeg_free_string(outPtr)
        } else {
            outputString = ""
        }

        return FFmpegExecutionResult(
            returnCode: raw.return_code,
            output: outputString,
            durationMilliseconds: raw.duration_ms
        )
    }
}
