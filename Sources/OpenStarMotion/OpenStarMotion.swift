import Foundation
import Metal

public enum OpenStarMotionError: Error, Sendable, LocalizedError {
    case shaderLibraryLoadFailed(String)
    case shaderFunctionNotFound(String)
    case pipelineCreationFailed(String)
    case opticalFlowComputationFailed(String)
    case invalidClipEdit(String)

    public var errorDescription: String? {
        switch self {
        case .shaderLibraryLoadFailed(let reason):
            return "Failed to load OpenStarMotion Metal library: \(reason)"
        case .shaderFunctionNotFound(let name):
            return "Motion Metal entrypoint '\(name)' was not found."
        case .pipelineCreationFailed(let reason):
            return "Failed to build OpenStarMotion Metal pipeline: \(reason)"
        case .opticalFlowComputationFailed(let reason):
            return "Vision optical flow computation failed: \(reason)"
        case .invalidClipEdit(let reason):
            return "Invalid timeline edit operation: \(reason)"
        }
    }
}

/// Loads compiled `default.metallib` or compiles `OpenStarMotionTypes.h` +
/// `OpticalFlowAndTransitions.metal` from `Bundle.module`.
public enum MotionShaderLibraryLoader {
    private static let shaderResources: [(name: String, ext: String)] = [
        ("OpenStarMotionTypes", "h"),
        ("OpticalFlowAndTransitions", "metal")
    ]

    public static func loadLibrary(for device: any MTLDevice) throws -> any MTLLibrary {
        if let precompiled = try? device.makeDefaultLibrary(bundle: Bundle.module) {
            return precompiled
        }

        var combinedSource = ""
        for item in shaderResources {
            guard let url = resolveResourceURL(name: item.name, ext: item.ext) else {
                throw OpenStarMotionError.shaderLibraryLoadFailed(
                    "Missing shader file '\(item.name).\(item.ext)' in Bundle.module."
                )
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            let stripped = text.replacingOccurrences(of: "#include \"OpenStarMotionTypes.h\"", with: "")
            combinedSource += "\n// === \(item.name).\(item.ext) ===\n" + stripped + "\n"
        }

        let options = MTLCompileOptions()
        options.fastMathEnabled = true
        do {
            return try device.makeLibrary(source: combinedSource, options: options)
        } catch {
            throw OpenStarMotionError.shaderLibraryLoadFailed(error.localizedDescription)
        }
    }

    private static func resolveResourceURL(name: String, ext: String) -> URL? {
        if let direct = Bundle.module.url(forResource: name, withExtension: ext) {
            return direct
        }
        return Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Shaders")
    }
}
