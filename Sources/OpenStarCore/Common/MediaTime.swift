import Foundation
import CoreMedia

/// Supported project and clip frame rates (24, 25, 30, 48, 50, 60, 120 fps, plus custom rational).
public enum FrameRate: Sendable, Codable, Hashable, CaseIterable {
    case fps24
    case fps25
    case fps30
    case fps48
    case fps50
    case fps60
    case fps120
    case custom(numerator: Int32, denominator: Int32)

    public static var allCases: [FrameRate] {
        [.fps24, .fps25, .fps30, .fps48, .fps50, .fps60, .fps120]
    }

    public var rational: (numerator: Int32, denominator: Int32) {
        switch self {
        case .fps24: return (24, 1)
        case .fps25: return (25, 1)
        case .fps30: return (30, 1)
        case .fps48: return (48, 1)
        case .fps50: return (50, 1)
        case .fps60: return (60, 1)
        case .fps120: return (120, 1)
        case .custom(let numerator, let denominator):
            return (max(1, numerator), max(1, denominator))
        }
    }

    public var framesPerSecond: Double {
        let r = rational
        return Double(r.numerator) / Double(r.denominator)
    }

    public var displayLabel: String {
        switch self {
        case .fps24: return "24 fps"
        case .fps25: return "25 fps"
        case .fps30: return "30 fps"
        case .fps48: return "48 fps"
        case .fps50: return "50 fps"
        case .fps60: return "60 fps"
        case .fps120: return "120 fps"
        case .custom(let num, let den):
            let value = Double(num) / Double(max(1, den))
            return String(format: "%.2f fps", value)
        }
    }

    /// Exact duration of a single frame in canonical MediaTime ticks.
    public var frameDuration: MediaTime {
        let r = rational
        let ticksPerSecond = Int64(MediaTime.canonicalTimescale)
        let scaled = ticksPerSecond * Int64(r.denominator)
        if scaled % Int64(r.numerator) == 0 {
            return MediaTime(value: scaled / Int64(r.numerator), timescale: MediaTime.canonicalTimescale)
        }
        return MediaTime(value: Int64(r.denominator), timescale: r.numerator)
    }
}

/// Rational media timestamp modeled cleanly after CMTime without requiring CoreMedia at the core model layer.
/// Canonical timescale 60,000 divides 24, 25, 30, 48, 50, 60, 120, and 1,000 evenly.
public struct MediaTime: Sendable, Codable, Hashable, Comparable {
    public static let canonicalTimescale: Int32 = 60_000
    public static let zero = MediaTime(value: 0, timescale: canonicalTimescale)

    public var value: Int64
    public var timescale: Int32

    public init(value: Int64, timescale: Int32 = MediaTime.canonicalTimescale) {
        self.value = value
        self.timescale = Swift.max(1, timescale)
    }

    public init(seconds: Double, timescale: Int32 = MediaTime.canonicalTimescale) {
        let ts = Swift.max(1, timescale)
        let scaled = (seconds * Double(ts)).rounded()
        if scaled >= Double(Int64.max) {
            self.value = Int64.max
        } else if scaled <= Double(Int64.min) {
            self.value = Int64.min
        } else {
            self.value = Int64(scaled)
        }
        self.timescale = ts
    }

    public init(frameIndex: Int64, frameRate: FrameRate) {
        let frameDur = frameRate.frameDuration
        let (product, overflow) = frameIndex.multipliedReportingOverflow(by: frameDur.value)
        self.value = overflow ? (frameIndex >= 0 ? Int64.max : Int64.min) : product
        self.timescale = frameDur.timescale
    }

    public var seconds: Double {
        Double(value) / Double(timescale)
    }

    public func converted(toTimescale targetTimescale: Int32) -> MediaTime {
        let ts = Swift.max(1, targetTimescale)
        if ts == timescale { return self }
        let ratio = (Double(value) * Double(ts)) / Double(timescale)
        let rounded = ratio.rounded()
        if rounded >= Double(Int64.max) {
            return MediaTime(value: Int64.max, timescale: ts)
        } else if rounded <= Double(Int64.min) {
            return MediaTime(value: Int64.min, timescale: ts)
        }
        return MediaTime(value: Int64(rounded), timescale: ts)
    }

    public func stepping(frames deltaFrames: Int64, at frameRate: FrameRate) -> MediaTime {
        let offset = MediaTime(frameIndex: deltaFrames, frameRate: frameRate)
        return self + offset
    }

    public func frameIndex(at frameRate: FrameRate) -> Int64 {
        Int64((seconds * frameRate.framesPerSecond).rounded(.down))
    }

    public func clamped(to range: MediaTimeRange) -> MediaTime {
        if self < range.start { return range.start }
        if self > range.end { return range.end }
        return self
    }

    public static func max(_ lhs: MediaTime, _ rhs: MediaTime) -> MediaTime {
        lhs < rhs ? rhs : lhs
    }

    public static func min(_ lhs: MediaTime, _ rhs: MediaTime) -> MediaTime {
        lhs < rhs ? lhs : rhs
    }

    // MARK: - Exact Rational Comparison & Hashing (iOS 17+ 128-bit full-width arithmetic)

    private var reducedFraction: (numerator: Int64, denominator: Int64) {
        if value == 0 { return (0, 1) }
        let absVal = value.magnitude
        let absTs = UInt64(Swift.max(1, timescale))
        let divisor = Self.gcd(absVal, absTs)
        let reducedMag = absVal / divisor
        let reducedDen = Int64(absTs / divisor)
        if value < 0 {
            if reducedMag == UInt64(Int64.max) &+ 1 {
                return (Int64.min, reducedDen)
            }
            return (-Int64(reducedMag), reducedDen)
        }
        return (Int64(reducedMag), reducedDen)
    }

    public func hash(into hasher: inout Hasher) {
        let reduced = reducedFraction
        hasher.combine(reduced.numerator)
        hasher.combine(reduced.denominator)
    }

    public static func == (lhs: MediaTime, rhs: MediaTime) -> Bool {
        if lhs.timescale == rhs.timescale {
            return lhs.value == rhs.value
        }
        if lhs.value == 0 && rhs.value == 0 {
            return true
        }
        if (lhs.value < 0) != (rhs.value < 0) {
            return false
        }
        let lProd = lhs.value.magnitude.multipliedFullWidth(by: UInt64(rhs.timescale))
        let rProd = rhs.value.magnitude.multipliedFullWidth(by: UInt64(lhs.timescale))
        return lProd.high == rProd.high && lProd.low == rProd.low
    }

    public static func < (lhs: MediaTime, rhs: MediaTime) -> Bool {
        if lhs.timescale == rhs.timescale {
            return lhs.value < rhs.value
        }
        let lhsNeg = lhs.value < 0
        let rhsNeg = rhs.value < 0
        if lhsNeg != rhsNeg {
            return lhsNeg
        }
        let lProd = lhs.value.magnitude.multipliedFullWidth(by: UInt64(rhs.timescale))
        let rProd = rhs.value.magnitude.multipliedFullWidth(by: UInt64(lhs.timescale))
        if lhsNeg {
            // Both negative: lhs < rhs iff |lhs| > |rhs|
            if lProd.high != rProd.high { return lProd.high > rProd.high }
            return lProd.low > rProd.low
        } else {
            if lProd.high != rProd.high { return lProd.high < rProd.high }
            return lProd.low < rProd.low
        }
    }

    public static func + (lhs: MediaTime, rhs: MediaTime) -> MediaTime {
        if lhs.timescale == rhs.timescale {
            let (sum, overflow) = lhs.value.addingReportingOverflow(rhs.value)
            if !overflow {
                return MediaTime(value: sum, timescale: lhs.timescale)
            }
        }
        let commonTs = bestCommonTimescale(lhs.timescale, rhs.timescale)
        let l = lhs.converted(toTimescale: commonTs)
        let r = rhs.converted(toTimescale: commonTs)
        let (sum, overflow) = l.value.addingReportingOverflow(r.value)
        return MediaTime(value: overflow ? (l.value >= 0 ? Int64.max : Int64.min) : sum, timescale: commonTs)
    }

    public static func - (lhs: MediaTime, rhs: MediaTime) -> MediaTime {
        if lhs.timescale == rhs.timescale {
            let (diff, overflow) = lhs.value.subtractingReportingOverflow(rhs.value)
            if !overflow {
                return MediaTime(value: diff, timescale: lhs.timescale)
            }
        }
        let commonTs = bestCommonTimescale(lhs.timescale, rhs.timescale)
        let l = lhs.converted(toTimescale: commonTs)
        let r = rhs.converted(toTimescale: commonTs)
        let (diff, overflow) = l.value.subtractingReportingOverflow(r.value)
        return MediaTime(value: overflow ? (l.value >= r.value ? Int64.max : Int64.min) : diff, timescale: commonTs)
    }

    public static prefix func - (rhs: MediaTime) -> MediaTime {
        let negated = rhs.value == Int64.min ? Int64.max : -rhs.value
        return MediaTime(value: negated, timescale: rhs.timescale)
    }

    private static func gcd(_ a: UInt64, _ b: UInt64) -> UInt64 {
        var x = a
        var y = b
        while y != 0 {
            let r = x % y
            x = y
            y = r
        }
        return Swift.max(1, x)
    }

    private static func bestCommonTimescale(_ a: Int32, _ b: Int32) -> Int32 {
        let ua = UInt64(Swift.max(1, a))
        let ub = UInt64(Swift.max(1, b))
        let d = gcd(ua, ub)
        let lcm = (ua / d) * ub
        if lcm <= UInt64(Int32.max) {
            return Int32(lcm)
        }
        return canonicalTimescale
    }
}

/// Half-open or closed duration-backed time range [start, start + duration].
public struct MediaTimeRange: Sendable, Codable, Hashable {
    public var start: MediaTime
    public var duration: MediaTime

    public init(start: MediaTime, duration: MediaTime) {
        self.start = start
        self.duration = duration < .zero ? .zero : duration
    }

    public init(start: MediaTime, end: MediaTime) {
        self.start = start
        let rawDuration = end - start
        self.duration = rawDuration < .zero ? .zero : rawDuration
    }

    public var end: MediaTime {
        start + duration
    }

    public var isEmpty: Bool {
        duration <= .zero
    }

    public func contains(_ time: MediaTime) -> Bool {
        time >= start && time <= end
    }

    public func intersects(_ other: MediaTimeRange) -> Bool {
        start < other.end && other.start < end
    }

    public func clamped(to bounds: MediaTimeRange) -> MediaTimeRange {
        let clampedStart = MediaTime.max(start, bounds.start)
        let clampedEnd = MediaTime.min(end, bounds.end)
        if clampedEnd <= clampedStart {
            return MediaTimeRange(start: clampedStart, duration: .zero)
        }
        return MediaTimeRange(start: clampedStart, end: clampedEnd)
    }
}

public extension MediaTime {
    var cmTime: CMTime {
        CMTime(value: value, timescale: timescale)
    }

    init(_ cmTime: CMTime) {
        if cmTime.isValid && !cmTime.isIndefinite {
            self.value = cmTime.value
            self.timescale = Swift.max(1, cmTime.timescale)
        } else {
            self.value = 0
            self.timescale = MediaTime.canonicalTimescale
        }
    }
}

public extension MediaTimeRange {
    var cmTimeRange: CMTimeRange {
        CMTimeRange(start: start.cmTime, duration: duration.cmTime)
    }

    init(_ cmTimeRange: CMTimeRange) {
        self.init(start: MediaTime(cmTimeRange.start), duration: MediaTime(cmTimeRange.duration))
    }
}
