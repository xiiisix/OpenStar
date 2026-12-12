import CryptoKit
import Foundation
import OpenStarCore

/// Embedded asset entry inside a portable `.openstarpack` project archive with SHA-256 verification.
public struct PortableEmbeddedFile: Sendable, Codable, Equatable {
    public var relativePath: String
    public var sha256Hex: String
    public var byteCount: Int
    public var base64Data: String

    public init(relativePath: String, sha256Hex: String, byteCount: Int, base64Data: String) {
        self.relativePath = relativePath
        self.sha256Hex = sha256Hex
        self.byteCount = byteCount
        self.base64Data = base64Data
    }
}

/// Self-contained `.openstarpack` file envelope carrying a complete `OpenStarProject` plus all
/// referenced media, custom `.cube` LUTs, custom fonts, and optional baked proxy clips.
public struct PortableProjectBundle: Sendable, Codable, Equatable {
    public static let fileExtension = "openstarpack"
    public static let bundleFormatVersion: Int = 1

    public var formatVersion: Int
    public var exportedAt: Date
    public var project: OpenStarProject
    public var embeddedFiles: [PortableEmbeddedFile]

    public init(
        formatVersion: Int = PortableProjectBundle.bundleFormatVersion,
        exportedAt: Date = Date(),
        project: OpenStarProject,
        embeddedFiles: [PortableEmbeddedFile]
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.project = project
        self.embeddedFiles = embeddedFiles
    }
}

/// Summary returned after exporting or importing a portable `.openstarpack` project bundle.
public struct PortableBundleReport: Sendable, Equatable {
    public var bundleURL: URL
    public var projectID: ProjectID
    public var embeddedFileCount: Int
    public var totalBundleBytes: Int64

    public init(bundleURL: URL, projectID: ProjectID, embeddedFileCount: Int, totalBundleBytes: Int64) {
        self.bundleURL = bundleURL
        self.projectID = projectID
        self.embeddedFileCount = embeddedFileCount
        self.totalBundleBytes = totalBundleBytes
    }
}

/// Archives and unpacks self-contained `.openstarpack` project packages with per-file SHA-256
/// integrity verification so creators can AirDrop or share full edits (media + LUTs + fonts + DAG)
/// between iPhones with zero missing assets.
public final class PortableBundleArchiver: Sendable {
    public let store: ProjectStore

    public init(store: ProjectStore = ProjectStore()) {
        self.store = store
    }

    /// Exports `project` and every existing referenced file inside `projectDirectory` into a single
    /// SHA-256 verified `.openstarpack` archive file.
    @discardableResult
    public func exportBundle(
        project: OpenStarProject,
        projectDirectory: URL,
        to bundleURL: URL,
        includeBakedProxies: Bool = false
    ) throws -> PortableBundleReport {
        let fm = FileManager.default
        var files: [PortableEmbeddedFile] = []

        let sortedAssets = project.assets.values.sorted { $0.relativePath < $1.relativePath }
        for asset in sortedAssets {
            if asset.kind == .bakedClip && !includeBakedProxies {
                continue
            }
            let fileURL = projectDirectory.appendingPathComponent(asset.relativePath)
            guard fm.fileExists(atPath: fileURL.path),
                  let rawData = try? Data(contentsOf: fileURL) else {
                continue
            }
            let digest = Self.sha256Hex(rawData)
            files.append(PortableEmbeddedFile(
                relativePath: asset.relativePath,
                sha256Hex: digest,
                byteCount: rawData.count,
                base64Data: rawData.base64EncodedString()
            ))
        }

        let bundle = PortableProjectBundle(project: project, embeddedFiles: files)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let payload = try encoder.encode(bundle)

        try fm.createDirectory(at: bundleURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try payload.write(to: bundleURL, options: .atomic)

        return PortableBundleReport(
            bundleURL: bundleURL,
            projectID: project.id,
            embeddedFileCount: files.count,
            totalBundleBytes: Int64(payload.count)
        )
    }

    /// Unpacks a `.openstarpack` archive into `destinationRoot/<freshProjectID>/`, verifying every
    /// embedded file's SHA-256 digest and blocking path-traversal attacks (`..` segments).
    public func importBundle(
        from bundleURL: URL,
        into destinationRoot: URL
    ) throws -> (project: OpenStarProject, directory: URL, verifiedFileCount: Int) {
        let rawData = try Data(contentsOf: bundleURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let bundle: PortableProjectBundle
        do {
            bundle = try decoder.decode(PortableProjectBundle.self, from: rawData)
        } catch {
            throw OpenStarError.corruptProjectData(reason: "Invalid .openstarpack bundle: \(error.localizedDescription)")
        }

        guard bundle.formatVersion == PortableProjectBundle.bundleFormatVersion else {
            throw OpenStarError.corruptProjectData(reason: "Unsupported .openstarpack version \(bundle.formatVersion).")
        }

        var importedProject = bundle.project
        importedProject.id = ProjectID()
        importedProject.updatedAt = Date()

        let fm = FileManager.default
        let destDir = destinationRoot.appendingPathComponent(importedProject.id.rawValue.uuidString, isDirectory: true)
        try fm.createDirectory(at: destDir.appendingPathComponent("Media", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: destDir.appendingPathComponent("Baked", isDirectory: true), withIntermediateDirectories: true)

        var verifiedCount = 0
        for file in bundle.embeddedFiles {
            // Security: reject directory traversal or absolute paths
            guard !file.relativePath.hasPrefix("/"),
                  !file.relativePath.split(separator: "/").contains("..") else {
                throw OpenStarError.corruptProjectData(reason: "Unsafe relative path '\(file.relativePath)' inside bundle.")
            }
            guard let decoded = Data(base64Encoded: file.base64Data) else {
                throw OpenStarError.corruptProjectData(reason: "Corrupt Base64 data for '\(file.relativePath)'.")
            }
            let actualHash = Self.sha256Hex(decoded)
            guard actualHash == file.sha256Hex else {
                throw OpenStarError.corruptProjectData(reason: "SHA-256 checksum mismatch for '\(file.relativePath)'.")
            }

            let outURL = destDir.appendingPathComponent(file.relativePath)
            try fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try decoded.write(to: outURL, options: .atomic)
            verifiedCount += 1
        }

        let projectFile = destDir.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        try store.save(importedProject, to: projectFile)

        return (importedProject, destDir, verifiedCount)
    }

    private static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
