import Foundation
import Metal

public enum OpenStarVisionError: Error, Sendable, LocalizedError {
    case shaderLibraryLoadFailed(String)
    case shaderFunctionNotFound(String)
    case pipelineCreationFailed(String)
    case segmentationFailed(String)
    case trackingFailed(String)
    case rasterizationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .shaderLibraryLoadFailed(let reason):
            return "Failed to load OpenStarVision Metal library: \(reason)"
        case .shaderFunctionNotFound(let name):
            return "Vision Metal entrypoint '\(name)' was not found."
        case .pipelineCreationFailed(let reason):
            return "Failed to build OpenStarVision Metal pipeline: \(reason)"
        case .segmentationFailed(let reason):
            return "AI Rotoscope segmentation failed: \(reason)"
        case .trackingFailed(let reason):
            return "Object tracking failed: \(reason)"
        case .rasterizationFailed(let reason):
            return "Bezier pen mask rasterization failed: \(reason)"
        }
    }
}

/// Loads compiled `default.metallib` or compiles `OpenStarVisionTypes.h` +
/// `VisionMaskAndMatteShaders.metal` from `Bundle.module`.
public enum VisionShaderLibraryLoader {
    private static let shaderResources: [(name: String, ext: String)] = [
        ("OpenStarVisionTypes", "h"),
        ("VisionMaskAndMatteShaders", "metal")
    ]

    public static func loadLibrary(for device: any MTLDevice) throws -> any MTLLibrary {
        if let precompiled = try? device.makeDefaultLibrary(bundle: Bundle.module) {
            return precompiled
        }

        var combinedSource = ""
        for item in shaderResources {
            guard let url = resolveResourceURL(name: item.name, ext: item.ext) else {
                throw OpenStarVisionError.shaderLibraryLoadFailed(
                    "Missing shader file '\(item.name).\(item.ext)' in Bundle.module."
                )
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            let stripped = text.replacingOccurrences(of: "#include \"OpenStarVisionTypes.h\"", with: "")
            combinedSource += "\n// === \(item.name).\(item.ext) ===\n" + stripped + "\n"
        }

        let options = MTLCompileOptions()
        options.fastMathEnabled = true
        do {
            return try device.makeLibrary(source: combinedSource, options: options)
        } catch {
            throw OpenStarVisionError.shaderLibraryLoadFailed(error.localizedDescription)
        }
    }

    private static func resolveResourceURL(name: String, ext: String) -> URL? {
        if let direct = Bundle.module.url(forResource: name, withExtension: ext) {
            return direct
        }
        return Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Shaders")
    }
}
