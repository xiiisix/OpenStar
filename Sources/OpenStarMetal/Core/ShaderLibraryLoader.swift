import Foundation
import Metal

/// Loads OpenStarMetal's compiled `default.metallib` when available (Xcode iOS / Simulator builds),
/// or compiles the `.h`/`.metal` shader files directly from `Bundle.module` at runtime.
public enum ShaderLibraryLoader {
    private static let shaderResourceNames: [(name: String, ext: String)] = [
        ("OpenStarMetalTypes", "h"),
        ("BackgroundAndGenerators", "metal"),
        ("BlendModes", "metal"),
        ("LayerCompositor", "metal")
    ]

    public static func loadLibrary(for device: any MTLDevice) throws -> any MTLLibrary {
        if let precompiled = try? device.makeDefaultLibrary(bundle: Bundle.module) {
            return precompiled
        }

        var combinedSource = ""
        for entry in shaderResourceNames {
            guard let url = resolveResourceURL(name: entry.name, ext: entry.ext) else {
                throw OpenStarMetalError.shaderLibraryLoadFailed(
                    "Missing shader resource '\(entry.name).\(entry.ext)' in Bundle.module."
                )
            }
            let rawText = try String(contentsOf: url, encoding: .utf8)
            if entry.ext == "h" {
                combinedSource += rawText + "\n"
            } else {
                let stripped = rawText.replacingOccurrences(
                    of: "#include \"OpenStarMetalTypes.h\"",
                    with: ""
                )
                combinedSource += "\n// === \(entry.name).\(entry.ext) ===\n" + stripped + "\n"
            }
        }

        let options = MTLCompileOptions()
        options.fastMathEnabled = true
        do {
            return try device.makeLibrary(source: combinedSource, options: options)
        } catch {
            throw OpenStarMetalError.shaderLibraryLoadFailed(error.localizedDescription)
        }
    }

    private static func resolveResourceURL(name: String, ext: String) -> URL? {
        if let direct = Bundle.module.url(forResource: name, withExtension: ext) {
            return direct
        }
        return Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Shaders")
    }
}
