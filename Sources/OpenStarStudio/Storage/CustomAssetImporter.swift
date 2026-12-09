import CoreText
import Foundation
import OpenStarCore
import OpenStarShaders

/// Result returned when importing a `.cube` 3D LUT into a project and Metal `CubeLUTCache`.
public struct ImportedLUTAsset: Sendable, Equatable {
    public var asset: MediaAsset
    public var fileURL: URL
    public var title: String
    public var dimension: Int

    public init(asset: MediaAsset, fileURL: URL, title: String, dimension: Int) {
        self.asset = asset
        self.fileURL = fileURL
        self.title = title
        self.dimension = dimension
    }
}

/// Result returned when importing a custom `.ttf`/`.otf` font into a project.
public struct ImportedFontAsset: Sendable, Equatable {
    public var asset: MediaAsset
    public var fileURL: URL
    public var postScriptName: String

    public init(asset: MediaAsset, fileURL: URL, postScriptName: String) {
        self.asset = asset
        self.fileURL = fileURL
        self.postScriptName = postScriptName
    }
}

/// Validates, copies, and registers custom `.cube` 3D LUTs and `.ttf`/`.otf` typography fonts
/// into an `.openstar` project container and live GPU caches.
public final class CustomAssetImporter: @unchecked Sendable {
    public let renderStack: OpenStarRenderStack

    public init(renderStack: OpenStarRenderStack) {
        self.renderStack = renderStack
    }

    /// Parses and validates a `.cube` 3D LUT file, copies it into `Media/LUTs/`, uploads the
    /// `MTLTextureType.type3D` texture directly into `renderStack.effectPipeline.lutCache`,
    /// and registers `MediaAsset(kind: .lut3D)` inside `project`.
    public func importCubeLUT(
        from sourceURL: URL,
        into project: inout OpenStarProject,
        projectDirectory: URL
    ) throws -> ImportedLUTAsset {
        let parsed = try CubeLUTParser.parse(fileURL: sourceURL)

        let fm = FileManager.default
        let lutsDir = projectDirectory.appendingPathComponent("Media/LUTs", isDirectory: true)
        try fm.createDirectory(at: lutsDir, withIntermediateDirectories: true)

        let fileName = "\(UUID().uuidString).cube"
        let destURL = lutsDir.appendingPathComponent(fileName)
        try fm.copyItem(at: sourceURL, to: destURL)

        let asset = MediaAsset(
            kind: .lut3D,
            relativePath: "Media/LUTs/\(fileName)",
            originalFilename: sourceURL.lastPathComponent
        )
        _ = try renderStack.effectPipeline.lutCache.register(assetID: asset.id, lut: parsed)
        project.registerAsset(asset)

        return ImportedLUTAsset(
            asset: asset,
            fileURL: destURL,
            title: parsed.title,
            dimension: parsed.dimension
        )
    }

    /// Validates a `.ttf`/`.otf` font file via `CoreText`, copies it into `Media/Fonts/`,
    /// and registers `MediaAsset(kind: .font)` inside `project`.
    public func importCustomFont(
        from sourceURL: URL,
        into project: inout OpenStarProject,
        projectDirectory: URL
    ) throws -> ImportedFontAsset {
        let ext = sourceURL.pathExtension.lowercased()
        guard ext == "ttf" || ext == "otf" || ext == "ttc" else {
            throw OpenStarStudioError.unsupportedMediaImport("Unsupported font extension '.\(ext)'.")
        }

        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(sourceURL as CFURL) as? [CTFontDescriptor]
        guard let firstDesc = descriptors?.first else {
            throw OpenStarStudioError.unsupportedMediaImport("CoreText could not read font at '\(sourceURL.lastPathComponent)'.")
        }
        let psName = (CTFontDescriptorCopyAttribute(firstDesc, kCTFontNameAttribute) as? String)
            ?? sourceURL.deletingPathExtension().lastPathComponent

        let fm = FileManager.default
        let fontsDir = projectDirectory.appendingPathComponent("Media/Fonts", isDirectory: true)
        try fm.createDirectory(at: fontsDir, withIntermediateDirectories: true)

        let fileName = "\(UUID().uuidString).\(ext)"
        let destURL = fontsDir.appendingPathComponent(fileName)
        try fm.copyItem(at: sourceURL, to: destURL)

        let asset = MediaAsset(
            kind: .font,
            relativePath: "Media/Fonts/\(fileName)",
            originalFilename: sourceURL.lastPathComponent
        )
        project.registerAsset(asset)

        return ImportedFontAsset(
            asset: asset,
            fileURL: destURL,
            postScriptName: psName
        )
    }
}
