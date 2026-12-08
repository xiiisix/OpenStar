import Foundation

/// Normalized 2D coordinate where `(0.5, 0.5)` is canvas center,
/// `(0, 0)` is top-left, and `(1, 1)` is bottom-right.
public struct NormalizedPoint: Sendable, Codable, Hashable {
    public static let zero = NormalizedPoint(x: 0.0, y: 0.0)
    public static let center = NormalizedPoint(x: 0.5, y: 0.5)
    public static let topLeft = NormalizedPoint(x: 0.0, y: 0.0)
    public static let bottomRight = NormalizedPoint(x: 1.0, y: 1.0)

    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Normalized rectangle in `[0, 1]` canvas coordinate space.
public struct NormalizedRect: Sendable, Codable, Hashable {
    public static let unit = NormalizedRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)

    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct Vector2D: Sendable, Codable, Hashable {
    public static let zero = Vector2D(x: 0.0, y: 0.0)
    public static let one = Vector2D(x: 1.0, y: 1.0)

    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct Vector3D: Sendable, Codable, Hashable {
    public static let zero = Vector3D(x: 0.0, y: 0.0, z: 0.0)

    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

public struct PixelSize: Sendable, Codable, Hashable {
    public static let hd1080Portrait = PixelSize(width: 1080, height: 1920)
    public static let hd1080Landscape = PixelSize(width: 1920, height: 1080)
    public static let uhd4KPortrait = PixelSize(width: 2160, height: 3840)
    public static let square1080 = PixelSize(width: 1080, height: 1080)

    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = max(2, width)
        self.height = max(2, height)
    }

    public var aspectRatio: Double {
        Double(width) / Double(max(1, height))
    }
}

/// All Video Star / OpenStar aspect ratio presets plus custom pixel dimensions.
public enum AspectRatioPreset: Sendable, Codable, Hashable, CaseIterable {
    case portrait9x16
    case square1x1
    case landscape16x9
    case portrait4x5
    case portrait3x4
    case anamorphic235x1
    case ultrawide21x9
    case custom(width: Int, height: Int)

    public static var allCases: [AspectRatioPreset] {
        [
            .portrait9x16,
            .square1x1,
            .landscape16x9,
            .portrait4x5,
            .portrait3x4,
            .anamorphic235x1,
            .ultrawide21x9
        ]
    }

    public var displayName: String {
        switch self {
        case .portrait9x16: return "9:16"
        case .square1x1: return "1:1"
        case .landscape16x9: return "16:9"
        case .portrait4x5: return "4:5"
        case .portrait3x4: return "3:4"
        case .anamorphic235x1: return "2.35:1"
        case .ultrawide21x9: return "21:9"
        case .custom(let width, let height): return "\(width)×\(height)"
        }
    }

    public var ratio: Double {
        switch self {
        case .portrait9x16: return 9.0 / 16.0
        case .square1x1: return 1.0
        case .landscape16x9: return 16.0 / 9.0
        case .portrait4x5: return 4.0 / 5.0
        case .portrait3x4: return 3.0 / 4.0
        case .anamorphic235x1: return 2.35
        case .ultrawide21x9: return 21.0 / 9.0
        case .custom(let w, let h): return Double(max(1, w)) / Double(max(1, h))
        }
    }

    /// Resolves even-aligned pixel dimensions anchored to a given short edge (default 1080px).
    public func resolvedPixelSize(shortEdge: Int = 1080) -> PixelSize {
        if case .custom(let w, let h) = self {
            return PixelSize(width: Self.evenAligned(w), height: Self.evenAligned(h))
        }
        let base = max(240, Self.evenAligned(shortEdge))
        let r = ratio
        if r >= 1.0 {
            let h = base
            let w = Self.evenAligned(Int((Double(h) * r).rounded()))
            return PixelSize(width: w, height: h)
        } else {
            let w = base
            let h = Self.evenAligned(Int((Double(w) / r).rounded()))
            return PixelSize(width: w, height: h)
        }
    }

    private static func evenAligned(_ value: Int) -> Int {
        let clamped = max(2, value)
        return clamped % 2 == 0 ? clamped : clamped + 1
    }
}

/// Linear or sRGB normalized floating-point RGBA color.
public struct ColorRGBA: Sendable, Codable, Hashable {
    public static let clear = ColorRGBA(r: 0, g: 0, b: 0, a: 0)
    public static let black = ColorRGBA(r: 0, g: 0, b: 0, a: 1)
    public static let white = ColorRGBA(r: 1, g: 1, b: 1, a: 1)
    public static let red = ColorRGBA(r: 1, g: 0, b: 0, a: 1)
    public static let green = ColorRGBA(r: 0, g: 1, b: 0, a: 1)
    public static let blue = ColorRGBA(r: 0, g: 0, b: 1, a: 1)
    public static let neonCyan = ColorRGBA(r: 0.0, g: 0.94, b: 1.0, a: 1.0)
    public static let neonMagenta = ColorRGBA(r: 1.0, g: 0.12, b: 0.68, a: 1.0)
    public static let neonViolet = ColorRGBA(r: 0.56, g: 0.25, b: 1.0, a: 1.0)

    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = min(max(r, 0.0), 1.0)
        self.g = min(max(g, 0.0), 1.0)
        self.b = min(max(b, 0.0), 1.0)
        self.a = min(max(a, 0.0), 1.0)
    }

    public init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6 || cleaned.count == 8,
              let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        if cleaned.count == 6 {
            self.r = Double((value >> 16) & 0xFF) / 255.0
            self.g = Double((value >> 8) & 0xFF) / 255.0
            self.b = Double(value & 0xFF) / 255.0
            self.a = 1.0
        } else {
            self.r = Double((value >> 24) & 0xFF) / 255.0
            self.g = Double((value >> 16) & 0xFF) / 255.0
            self.b = Double((value >> 8) & 0xFF) / 255.0
            self.a = Double(value & 0xFF) / 255.0
        }
    }

    public var hexStringRGBA: String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        let ai = Int((a * 255.0).rounded())
        return String(format: "#%02X%02X%02X%02X", ri, gi, bi, ai)
    }
}

public struct GradientStop: Sendable, Codable, Hashable {
    public var position: Double
    public var color: ColorRGBA

    public init(position: Double, color: ColorRGBA) {
        self.position = min(max(position, 0.0), 1.0)
        self.color = color
    }
}

public enum GradientKind: String, Sendable, Codable, Hashable {
    case linear
    case radial
    case angular
}

public struct GradientSpec: Sendable, Codable, Hashable {
    public var kind: GradientKind
    public var stops: [GradientStop]
    public var angleDegrees: Double
    public var center: NormalizedPoint

    public init(
        kind: GradientKind = .linear,
        stops: [GradientStop] = [
            GradientStop(position: 0.0, color: .neonViolet),
            GradientStop(position: 1.0, color: .neonCyan)
        ],
        angleDegrees: Double = 45.0,
        center: NormalizedPoint = .center
    ) {
        self.kind = kind
        self.stops = stops.sorted { $0.position < $1.position }
        self.angleDegrees = angleDegrees
        self.center = center
    }
}

public struct CropInsets: Sendable, Codable, Hashable {
    public static let zero = CropInsets(top: 0, bottom: 0, left: 0, right: 0)

    public var top: Double
    public var bottom: Double
    public var left: Double
    public var right: Double

    public init(top: Double = 0, bottom: Double = 0, left: Double = 0, right: Double = 0) {
        self.top = min(max(top, 0.0), 1.0)
        self.bottom = min(max(bottom, 0.0), 1.0)
        self.left = min(max(left, 0.0), 1.0)
        self.right = min(max(right, 0.0), 1.0)
    }
}
