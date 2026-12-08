import XCTest
@testable import OpenStarFFmpeg

final class FFmpegCommandAndProbeTests: XCTestCase {
    func testCommandBuilderProducesOrderedArguments() {
        let input = URL(fileURLWithPath: "/tmp/in clip.mkv")
        let output = URL(fileURLWithPath: "/tmp/out.mp4")
        let args = FFmpegCommandBuilder()
            .input(input, startSeconds: 1.5, durationSeconds: 2.0)
            .videoFilters(["scale=640:-2", "fps=30"])
            .videoCodec(.mpeg4)
            .videoBitrate(megabitsPerSecond: 8.0)
            .audioCodec(.aac)
            .output(output)

        XCTAssertEqual(args, [
            "-hide_banner", "-y",
            "-ss", "1.500", "-t", "2.000", "-i", "/tmp/in clip.mkv",
            "-vf", "scale=640:-2,fps=30",
            "-c:v", "mpeg4",
            "-b:v", "8000k",
            "-c:a", "aac",
            "/tmp/out.mp4"
        ])
    }

    func testPresetsContainExpectedFilters() {
        let i = URL(fileURLWithPath: "/tmp/a.webm")
        let o = URL(fileURLWithPath: "/tmp/b.mov")

        let proxy = FFmpegPresets.editingProxy(input: i, output: o, shortEdge: 721, fps: 29.97)
        XCTAssertTrue(proxy.contains("h264_videotoolbox"))
        XCTAssertTrue(proxy.contains { $0.contains("720") && $0.contains("fps=29.970") })
        XCTAssertEqual(proxy.last, "/tmp/b.mov")

        let wav = FFmpegPresets.extractAudioWAV(input: i, output: o)
        XCTAssertTrue(wav.contains("-vn"))
        XCTAssertTrue(wav.contains("pcm_s16le"))

        let gif = FFmpegPresets.animatedGIF(input: i, output: o, width: 320, fps: 12)
        XCTAssertTrue(gif.contains { $0.contains("palettegen") && $0.contains("paletteuse") && $0.contains("fps=12") })

        let rev = FFmpegPresets.reverse(input: i, output: o, codec: .mpeg4)
        XCTAssertTrue(rev.contains("reverse"))
        XCTAssertTrue(rev.contains("areverse"))
    }

    func testProbeJSONParsingToleratesLogNoise() throws {
        let output = """
        [info] some log line
        {
          "streams": [
            {"index": 0, "codec_type": "video", "codec_name": "h264", "width": 1920, "height": 1080, "avg_frame_rate": "30000/1001", "r_frame_rate": "30000/1001"},
            {"index": 1, "codec_type": "audio", "codec_name": "aac", "sample_rate": "48000", "channels": 2, "avg_frame_rate": "0/0"}
          ],
          "format": {"format_name": "mov,mp4,m4a,3gp,3g2,mj2", "duration": "12.345000", "size": "1048576", "bit_rate": "679000"}
        }
        trailing
        """
        let info = try MediaProbeInfo.parse(ffprobeJSON: output)
        XCTAssertEqual(info.streams.count, 2)
        XCTAssertEqual(info.videoStreams.first?.width, 1920)
        XCTAssertEqual(info.videoStreams.first?.codecName, "h264")
        XCTAssertEqual(info.videoStreams.first?.frameRate ?? 0, 29.97, accuracy: 0.01)
        XCTAssertEqual(info.audioStreams.first?.sampleRate, 48_000)
        XCTAssertEqual(info.audioStreams.first?.channels, 2)
        XCTAssertNil(info.audioStreams.first?.frameRate)
        XCTAssertEqual(info.durationSeconds ?? 0, 12.345, accuracy: 1e-6)
        XCTAssertEqual(info.sizeBytes, 1_048_576)
        XCTAssertEqual(info.bitRate, 679_000)
    }

    func testProbeJSONParsingRejectsGarbage() {
        XCTAssertThrowsError(try MediaProbeInfo.parse(ffprobeJSON: "no json here"))
        XCTAssertNil(MediaProbeInfo.parseRational("0/0"))
        XCTAssertEqual(MediaProbeInfo.parseRational("60/1"), 60.0)
    }
}
