import Foundation

public enum FFmpegError: Error, Sendable, Equatable {
    /// The native FFmpeg frameworks are not loaded into the process.
    case notLinked
    /// FFmpeg / FFprobe exited with a non-zero return code.
    case executionFailed(returnCode: Int32, log: String)
    /// FFprobe produced output that could not be parsed as JSON media information.
    case invalidProbeOutput(String)
}

/// Sendable, value-typed media information parsed from `ffprobe -print_format json` output.
public struct MediaProbeInfo: Sendable, Equatable {
    public enum StreamKind: String, Sendable, Equatable {
        case video, audio, subtitle, data, attachment, unknown
    }

    public struct Stream: Sendable, Equatable {
        public var index: Int
        public var kind: StreamKind
        public var codecName: String?
        public var width: Int?
        public var height: Int?
        public var frameRate: Double?
        public var sampleRate: Int?
        public var channels: Int?

        public init(
            index: Int,
            kind: StreamKind,
            codecName: String? = nil,
            width: Int? = nil,
            height: Int? = nil,
            frameRate: Double? = nil,
            sampleRate: Int? = nil,
            channels: Int? = nil
        ) {
            self.index = index
            self.kind = kind
            self.codecName = codecName
            self.width = width
            self.height = height
            self.frameRate = frameRate
            self.sampleRate = sampleRate
            self.channels = channels
        }
    }

    public var formatName: String?
    public var durationSeconds: Double?
    public var sizeBytes: Int64?
    public var bitRate: Int64?
    public var streams: [Stream]

    public var videoStreams: [Stream] { streams.filter { $0.kind == .video } }
    public var audioStreams: [Stream] { streams.filter { $0.kind == .audio } }

    public init(
        formatName: String? = nil,
        durationSeconds: Double? = nil,
        sizeBytes: Int64? = nil,
        bitRate: Int64? = nil,
        streams: [Stream] = []
    ) {
        self.formatName = formatName
        self.durationSeconds = durationSeconds
        self.sizeBytes = sizeBytes
        self.bitRate = bitRate
        self.streams = streams
    }

    /// Parses ffprobe JSON. Tolerates leading/trailing log noise around the JSON object.
    public static func parse(ffprobeJSON output: String) throws -> MediaProbeInfo {
        guard
            let start = output.firstIndex(of: "{"),
            let end = output.lastIndex(of: "}"),
            start <= end
        else {
            throw FFmpegError.invalidProbeOutput(String(output.prefix(500)))
        }
        let json = String(output[start...end])
        let raw: RawProbe
        do {
            raw = try JSONDecoder().decode(RawProbe.self, from: Data(json.utf8))
        } catch {
            throw FFmpegError.invalidProbeOutput(String(output.prefix(500)))
        }

        let streams = (raw.streams ?? []).map { s in
            Stream(
                index: s.index ?? 0,
                kind: StreamKind(rawValue: s.codec_type ?? "") ?? .unknown,
                codecName: s.codec_name,
                width: s.width,
                height: s.height,
                frameRate: parseRational(s.avg_frame_rate) ?? parseRational(s.r_frame_rate),
                sampleRate: s.sample_rate.flatMap { Int($0) },
                channels: s.channels
            )
        }
        return MediaProbeInfo(
            formatName: raw.format?.format_name,
            durationSeconds: raw.format?.duration.flatMap { Double($0) },
            sizeBytes: raw.format?.size.flatMap { Int64($0) },
            bitRate: raw.format?.bit_rate.flatMap { Int64($0) },
            streams: streams
        )
    }

    /// Parses `"30000/1001"`-style rationals. Returns `nil` for `"0/0"` or malformed input.
    static func parseRational(_ text: String?) -> Double? {
        guard let text, !text.isEmpty else { return nil }
        let parts = text.split(separator: "/")
        if parts.count == 2, let num = Double(parts[0]), let den = Double(parts[1]) {
            guard den != 0, num != 0 else { return nil }
            return num / den
        }
        if parts.count == 1, let value = Double(parts[0]), value > 0 {
            return value
        }
        return nil
    }
}

private struct RawProbe: Decodable {
    var streams: [RawStream]?
    var format: RawFormat?
}

private struct RawStream: Decodable {
    var index: Int?
    var codec_type: String?
    var codec_name: String?
    var width: Int?
    var height: Int?
    var avg_frame_rate: String?
    var r_frame_rate: String?
    var sample_rate: String?
    var channels: Int?
}

private struct RawFormat: Decodable {
    var format_name: String?
    var duration: String?
    var size: String?
    var bit_rate: String?
}
