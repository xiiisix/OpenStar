import CoreText
import Foundation

/// Asset pack categories bundled natively inside `OpenStarAssets`.
public enum OpenStarAssetKind: String, CaseIterable, Codable, Sendable {
    case sticker
    case matte
    case lut
    case sfx
    case font
    case clip
    case model

    public var displayName: String {
        switch self {
        case .sticker: return "Stickers & Overlays"
        case .matte: return "Transition Mattes"
        case .lut: return "3D Color LUTs"
        case .sfx: return "Sound Effects"
        case .font: return "Bundled Fonts"
        case .clip: return "Animated Overlays"
        case .model: return "3D OBJ Props"
        }
    }

    public var mimeType: String {
        switch self {
        case .sticker, .matte: return "image/png"
        case .lut: return "text/plain"
        case .sfx: return "audio/wav"
        case .font: return "font/ttf"
        case .clip: return "image/gif"
        case .model: return "text/plain"
        }
    }
}

/// Metadata entry for a bundled creative media asset.
public struct OpenStarAssetItem: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String
    public let category: String
    public let path: String
    public let bytes: Int
    public let durationSeconds: Double?

    public init(
        id: String,
        name: String,
        category: String,
        path: String,
        bytes: Int,
        durationSeconds: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.path = path
        self.bytes = bytes
        self.durationSeconds = durationSeconds
    }
}

private struct RawAssetManifest: Codable, Sendable {
    let stickers: [OpenStarAssetItem]
    let mattes: [OpenStarAssetItem]
    let luts: [OpenStarAssetItem]
    let sfx: [OpenStarAssetItem]
    let fonts: [OpenStarAssetItem]
    let clips: [OpenStarAssetItem]
    let models: [OpenStarAssetItem]
}

/// Central Swift 6 catalog for all bundled stickers, transition mattes, `.cube` 3D LUTs,
/// studio WAV sound effects, SIL-OFL fonts, animated overlay clips, and `.obj` 3D prop models.
public enum OpenStarAssetCatalog: Sendable {
    public static var resourceBundle: Bundle { Bundle.module }

    private static let manifest: RawAssetManifest = {
        guard let url = Bundle.module.url(forResource: "manifest", withExtension: "json", subdirectory: "Resources")
            ?? Bundle.module.url(forResource: "manifest", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(RawAssetManifest.self, from: data) else {
            return RawAssetManifest(stickers: [], mattes: [], luts: [], sfx: [], fonts: [], clips: [], models: [])
        }
        return decoded
    }()

    public static func items(of kind: OpenStarAssetKind) -> [OpenStarAssetItem] {
        switch kind {
        case .sticker: return manifest.stickers
        case .matte: return manifest.mattes
        case .lut: return manifest.luts
        case .sfx: return manifest.sfx
        case .font: return manifest.fonts
        case .clip: return manifest.clips
        case .model: return manifest.models
        }
    }

    public static var totalAssetCount: Int {
        OpenStarAssetKind.allCases.reduce(0) { $0 + items(of: $1).count }
    }

    public static var summaryCounts: [String: Int] {
        var out: [String: Int] = ["total": totalAssetCount]
        for kind in OpenStarAssetKind.allCases {
            out[kind.rawValue] = items(of: kind).count
        }
        return out
    }

    public static func item(id: String) -> (kind: OpenStarAssetKind, item: OpenStarAssetItem)? {
        for kind in OpenStarAssetKind.allCases {
            if let found = items(of: kind).first(where: { $0.id == id }) {
                return (kind, found)
            }
        }
        return nil
    }

    public static func search(
        kind: OpenStarAssetKind,
        query: String = "",
        category: String? = nil,
        limit: Int = 60
    ) -> [OpenStarAssetItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cat = category?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pool = items(of: kind)
        let filtered = pool.filter { entry in
            if let cat, !cat.isEmpty, entry.category.lowercased() != cat {
                return false
            }
            if q.isEmpty { return true }
            return entry.name.lowercased().contains(q)
                || entry.category.lowercased().contains(q)
                || entry.id.lowercased().contains(q)
        }
        return Array(filtered.prefix(max(1, limit)))
    }

    /// Resolves the on-disk bundle URL for any bundled asset item.
    public static func url(for item: OpenStarAssetItem) -> URL? {
        let ns = item.path as NSString
        let dir = ns.deletingLastPathComponent
        let file = ns.lastPathComponent as NSString
        let ext = file.pathExtension
        let base = file.deletingPathExtension

        if let u = Bundle.module.url(forResource: base, withExtension: ext, subdirectory: "Resources/\(dir)") {
            return u
        }
        if let u = Bundle.module.url(forResource: base, withExtension: ext, subdirectory: dir) {
            return u
        }
        return Bundle.module.url(forResource: base, withExtension: ext)
    }

    /// Reads the raw bytes of a bundled asset item.
    public static func data(for item: OpenStarAssetItem) -> Data? {
        guard let fileURL = url(for: item) else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    /// Registers all bundled open-source `.ttf` fonts with iOS CoreText for native & canvas text rendering.
    @discardableResult
    public static func registerAllBundledFonts() -> Int {
        var registered = 0
        for fontItem in items(of: .font) {
            guard let fontURL = url(for: fontItem) else { continue }
            var err: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, &err) {
                registered += 1
            } else {
                // Already registered is still available
                registered += 1
            }
        }
        return registered
    }
}
