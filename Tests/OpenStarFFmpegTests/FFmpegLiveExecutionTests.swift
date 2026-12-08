import XCTest
@testable import OpenStarFFmpeg

/// Executes the real bundled FFmpeg / FFprobe binaries inside the iOS Simulator.
final class FFmpegLiveExecutionTests: XCTestCase {
    func testNativeFFmpegIsLinkedAndReportsVersion() async throws {
        XCTAssertTrue(FFmpegEngine.isLinked, "Native FFmpeg frameworks must be linked into the process.")
        XCTAssertNotEqual(FFmpegEngine.ffmpegVersion, "unknown")

        let result = try await FFmpegEngine.run(["-hide_banner", "-version"])
        XCTAssertTrue(result.succeeded, "ffmpeg -version failed (\(result.returnCode)): \(result.output.suffix(2000))")
    }

    func testEncodeSyntheticClipThenProbeIt() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("openstar-ffmpeg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let clip = dir.appendingPathComponent("synthetic.mp4")
        let encode = FFmpegCommandBuilder()
            .lavfiInput("testsrc=duration=1:size=320x240:rate=30")
            .videoCodec(.mpeg4)
            .pixelFormat("yuv420p")
            .output(clip)
        let encodeResult = try await FFmpegEngine.run(encode)
        XCTAssertTrue(encodeResult.succeeded, "encode failed (\(encodeResult.returnCode)): \(encodeResult.output.suffix(3000))")
        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.path(percentEncoded: false)))

        let info = try await FFmpegEngine.probe(clip)
        let video = try XCTUnwrap(info.videoStreams.first)
        XCTAssertEqual(video.width, 320)
        XCTAssertEqual(video.height, 240)
        XCTAssertEqual(video.codecName, "mpeg4")
        XCTAssertEqual(info.durationSeconds ?? 0, 1.0, accuracy: 0.2)

        // Reverse the clip through the preset and probe the result.
        let reversed = dir.appendingPathComponent("reversed.mp4")
        let reverseArgs = FFmpegCommandBuilder()
            .input(clip)
            .videoFilters(["reverse"])
            .videoCodec(.mpeg4)
            .pixelFormat("yuv420p")
            .output(reversed)
        try await FFmpegEngine.runChecked(reverseArgs)
        let reversedInfo = try await FFmpegEngine.probe(reversed)
        XCTAssertEqual(reversedInfo.videoStreams.first?.width, 320)
    }
}
