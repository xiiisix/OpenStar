import Foundation

/// Video encoders exposed by the bundled FFmpeg build.
public enum FFmpegVideoCodec: String, Sendable, CaseIterable {
    /// Apple hardware H.264 encoder via VideoToolbox.
    case h264VideoToolbox = "h264_videotoolbox"
    /// Apple hardware HEVC encoder via VideoToolbox.
    case hevcVideoToolbox = "hevc_videotoolbox"
    /// Software ProRes encoder.
    case proRes = "prores_ks"
    /// Portable software MPEG-4 Part 2 encoder (always available).
    case mpeg4 = "mpeg4"
    /// Stream copy (no re-encode).
    case copy = "copy"
}

/// Audio encoders exposed by the bundled FFmpeg build.
public enum FFmpegAudioCodec: String, Sendable, CaseIterable {
    case aac = "aac"
    case pcm16 = "pcm_s16le"
    case copy = "copy"
}

/// Pure, side-effect-free FFmpeg argument builder. Produces the argument vector passed to
/// `FFmpegEngine.run(_:)` (without the leading `ffmpeg` program name).
public struct FFmpegCommandBuilder: Sendable, Equatable {
    public private(set) var arguments: [String]

    public init(overwrite: Bool = true, hideBanner: Bool = true) {
        var args: [String] = []
        if hideBanner { args.append("-hide_banner") }
        if overwrite { args.append("-y") }
        self.arguments = args
    }

    public func input(_ url: URL, startSeconds: Double? = nil, durationSeconds: Double? = nil) -> FFmpegCommandBuilder {
        var copy = self
        if let startSeconds {
            copy.arguments += ["-ss", Self.seconds(startSeconds)]
        }
        if let durationSeconds {
            copy.arguments += ["-t", Self.seconds(durationSeconds)]
        }
        copy.arguments += ["-i", url.path(percentEncoded: false)]
        return copy
    }

    /// Adds a synthetic `lavfi` source (e.g. `testsrc=duration=1:size=320x240:rate=30`).
    public func lavfiInput(_ graph: String) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += ["-f", "lavfi", "-i", graph]
        return copy
    }

    public func videoCodec(_ codec: FFmpegVideoCodec) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += ["-c:v", codec.rawValue]
        return copy
    }

    public func noVideo() -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments.append("-vn")
        return copy
    }

    public func audioCodec(_ codec: FFmpegAudioCodec) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += ["-c:a", codec.rawValue]
        return copy
    }

    public func noAudio() -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments.append("-an")
        return copy
    }

    public func videoBitrate(megabitsPerSecond: Double) -> FFmpegCommandBuilder {
        var copy = self
        let kbps = Int((max(0.1, megabitsPerSecond) * 1000.0).rounded())
        copy.arguments += ["-b:v", "\(kbps)k"]
        return copy
    }

    public func frameRate(_ fps: Double) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += ["-r", Self.decimal(max(1.0, fps))]
        return copy
    }

    public func pixelFormat(_ format: String) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += ["-pix_fmt", format]
        return copy
    }

    public func videoFilters(_ filters: [String]) -> FFmpegCommandBuilder {
        guard !filters.isEmpty else { return self }
        var copy = self
        copy.arguments += ["-vf", filters.joined(separator: ",")]
        return copy
    }

    public func audioFilters(_ filters: [String]) -> FFmpegCommandBuilder {
        guard !filters.isEmpty else { return self }
        var copy = self
        copy.arguments += ["-af", filters.joined(separator: ",")]
        return copy
    }

    public func filterComplex(_ graph: String) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += ["-filter_complex", graph]
        return copy
    }

    public func extra(_ args: [String]) -> FFmpegCommandBuilder {
        var copy = self
        copy.arguments += args
        return copy
    }

    /// Finalizes the command with the output file.
    public func output(_ url: URL) -> [String] {
        arguments + [url.path(percentEncoded: false)]
    }

    static func seconds(_ value: Double) -> String {
        String(format: "%.3f", max(0.0, value))
    }

    static func decimal(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.3f", value)
    }
}

/// Ready-made FFmpeg recipes used by the editor (import conversion, audio extraction, GIF export, reverse).
public enum FFmpegPresets {
    /// Converts any FFmpeg-readable file (MKV, WebM, AVI, FLV, WMV, ...) into an AVFoundation-friendly
    /// editing proxy with an even-sized short edge and constant frame rate.
    public static func editingProxy(
        input: URL,
        output: URL,
        shortEdge: Int = 1080,
        fps: Double = 30.0,
        codec: FFmpegVideoCodec = .h264VideoToolbox,
        megabitsPerSecond: Double = 16.0
    ) -> [String] {
        let edge = max(2, shortEdge - shortEdge % 2)
        let scale = "scale='if(gt(iw,ih),-2,\(edge))':'if(gt(iw,ih),\(edge),-2)'"
        return FFmpegCommandBuilder()
            .input(input)
            .videoFilters([scale, "fps=\(FFmpegCommandBuilder.decimal(fps))"])
            .videoCodec(codec)
            .videoBitrate(megabitsPerSecond: megabitsPerSecond)
            .pixelFormat("yuv420p")
            .audioCodec(.aac)
            .extra(["-b:a", "192k", "-movflags", "+faststart"])
            .output(output)
    }

    /// Extracts the audio track as 16-bit PCM WAV (for waveform / FFT beat analysis).
    public static func extractAudioWAV(input: URL, output: URL, sampleRate: Int = 44_100) -> [String] {
        FFmpegCommandBuilder()
            .input(input)
            .noVideo()
            .audioCodec(.pcm16)
            .extra(["-ar", String(max(8_000, sampleRate)), "-ac", "2"])
            .output(output)
    }

    /// Single-pass high-quality animated GIF using palettegen/paletteuse.
    public static func animatedGIF(input: URL, output: URL, width: Int = 480, fps: Double = 15.0) -> [String] {
        let w = max(16, width)
        let graph = "fps=\(FFmpegCommandBuilder.decimal(fps)),scale=\(w):-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse"
        return FFmpegCommandBuilder()
            .input(input)
            .filterComplex(graph)
            .extra(["-loop", "0"])
            .output(output)
    }

    /// Reverses both video and audio of a clip.
    public static func reverse(input: URL, output: URL, codec: FFmpegVideoCodec = .h264VideoToolbox) -> [String] {
        FFmpegCommandBuilder()
            .input(input)
            .videoFilters(["reverse"])
            .audioFilters(["areverse"])
            .videoCodec(codec)
            .pixelFormat("yuv420p")
            .audioCodec(.aac)
            .output(output)
    }

    /// Container remux without re-encoding (e.g. MKV -> MP4 when codecs are already compatible).
    public static func remux(input: URL, output: URL) -> [String] {
        FFmpegCommandBuilder()
            .input(input)
            .extra(["-c", "copy", "-movflags", "+faststart"])
            .output(output)
    }
}
