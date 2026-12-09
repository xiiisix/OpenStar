import Foundation
@preconcurrency import Photos
import UIKit
import OpenStarCore

/// Lightweight project gallery metadata displayed on the Projects Hub screen.
public struct ProjectLibrarySummary: Sendable, Equatable, Identifiable {
    public var id: ProjectID
    public var name: String
    public var projectDirectory: URL
    public var projectFileURL: URL
    public var updatedAt: Date
    public var aspectRatio: AspectRatioPreset
    public var clipCount: Int
    public var durationSeconds: Double
    public var totalDiskBytes: Int64

    public init(
        id: ProjectID,
        name: String,
        projectDirectory: URL,
        projectFileURL: URL,
        updatedAt: Date,
        aspectRatio: AspectRatioPreset,
        clipCount: Int,
        durationSeconds: Double,
        totalDiskBytes: Int64
    ) {
        self.id = id
        self.name = name
        self.projectDirectory = projectDirectory
        self.projectFileURL = projectFileURL
        self.updatedAt = updatedAt
        self.aspectRatio = aspectRatio
        self.clipCount = clipCount
        self.durationSeconds = durationSeconds
        self.totalDiskBytes = totalDiskBytes
    }
}

/// Manages `.openstar` project bundles on disk (list, create, duplicate, rename, delete,
/// orphaned-file pruning, and DAG integrity auditing) plus iOS Photo Library saving.
public final class ProjectPackageManager: Sendable {
    public let store: ProjectStore

    public init(store: ProjectStore = ProjectStore()) {
        self.store = store
    }

    /// Default persistent projects directory (`Documents/OpenStarProjects`).
    public static var defaultProjectsRootURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("OpenStarProjects", isDirectory: true)
    }

    /// Creates a new project folder (`<root>/<ProjectID>/`) with `Media/`, `Baked/`, and `project.openstar`.
    @discardableResult
    public func createProject(
        name: String,
        canvas: CanvasSettings = CanvasSettings(),
        in rootDirectory: URL = ProjectPackageManager.defaultProjectsRootURL
    ) throws -> (project: OpenStarProject, directory: URL) {
        let fm = FileManager.default
        let project = OpenStarProject(name: name, canvas: canvas)
        let dir = rootDirectory.appendingPathComponent(project.id.rawValue.uuidString, isDirectory: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Media", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Baked", isDirectory: true), withIntermediateDirectories: true)

        let fileURL = dir.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        try store.save(project, to: fileURL)
        return (project, dir)
    }

    /// Scans `rootDirectory` and returns all valid `.openstar` projects sorted by most recently edited.
    public func listProjects(
        in rootDirectory: URL = ProjectPackageManager.defaultProjectsRootURL
    ) throws -> [ProjectLibrarySummary] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: rootDirectory.path) else {
            return []
        }

        let children = try fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )

        var summaries: [ProjectLibrarySummary] = []
        for dir in children {
            let fileURL = dir.appendingPathComponent("project.\(ProjectStore.fileExtension)")
            guard fm.fileExists(atPath: fileURL.path),
                  let project = try? store.load(from: fileURL) else {
                continue
            }
            let bytes = Self.directorySizeBytes(at: dir)
            summaries.append(ProjectLibrarySummary(
                id: project.id,
                name: project.name,
                projectDirectory: dir,
                projectFileURL: fileURL,
                updatedAt: project.updatedAt,
                aspectRatio: project.canvas.aspectRatio,
                clipCount: project.timeline.clips.count,
                durationSeconds: project.timeline.totalDuration.seconds,
                totalDiskBytes: bytes
            ))
        }

        summaries.sort { $0.updatedAt > $1.updatedAt }
        return summaries
    }

    /// Deep-copies an existing project bundle (including `Media/` and `Baked/`) under a brand-new `ProjectID`.
    public func duplicateProject(
        at sourceDirectory: URL,
        newName: String? = nil,
        in rootDirectory: URL = ProjectPackageManager.defaultProjectsRootURL
    ) throws -> (project: OpenStarProject, directory: URL) {
        let fm = FileManager.default
        let sourceFile = sourceDirectory.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        var copied = try store.load(from: sourceFile)
        copied.id = ProjectID()
        copied.name = newName ?? "\(copied.name) Copy"
        copied.createdAt = Date()
        copied.updatedAt = Date()

        let destDir = rootDirectory.appendingPathComponent(copied.id.rawValue.uuidString, isDirectory: true)
        try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try fm.copyItem(at: sourceDirectory, to: destDir)

        let destFile = destDir.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        try store.save(copied, to: destFile)
        return (copied, destDir)
    }

    /// Renames a project on disk atomically.
    @discardableResult
    public func renameProject(at projectDirectory: URL, to newName: String) throws -> OpenStarProject {
        let fileURL = projectDirectory.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        var project = try store.load(from: fileURL)
        project.name = newName
        project.updatedAt = Date()
        try store.save(project, to: fileURL)
        return project
    }

    /// Permanently removes a project bundle directory from disk.
    public func deleteProject(at projectDirectory: URL) throws {
        if FileManager.default.fileExists(atPath: projectDirectory.path) {
            try FileManager.default.removeItem(at: projectDirectory)
        }
    }

    /// Deletes orphaned files inside `Media/` and `Baked/` that are no longer referenced by `project.assets`.
    /// Returns the number of pruned files.
    @discardableResult
    public func pruneUnusedMedia(in project: OpenStarProject, projectDirectory: URL) throws -> Int {
        let fm = FileManager.default
        let activePaths = Set(project.assets.values.map { $0.relativePath })
        var prunedCount = 0

        for folder in ["Media", "Baked"] {
            let folderURL = projectDirectory.appendingPathComponent(folder, isDirectory: true)
            guard fm.fileExists(atPath: folderURL.path) else { continue }
            let files = try fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: [.isRegularFileKey], options: [])
            for file in files {
                let rel = "\(folder)/\(file.lastPathComponent)"
                if !activePaths.contains(rel) {
                    try fm.removeItem(at: file)
                    prunedCount += 1
                }
            }
        }
        return prunedCount
    }

    /// Audits every `BakeRecipe` DAG in `project` via `DAGValidator.validate(recipe:assets:)`.
    /// Returns a map of invalid `RecipeID` -> error description (empty when healthy).
    public func auditProjectRecipes(_ project: OpenStarProject) -> [RecipeID: String] {
        var issues: [RecipeID: String] = [:]
        for (recipeID, recipe) in project.recipes {
            do {
                try DAGValidator.validate(recipe: recipe, assets: project.assets)
            } catch {
                issues[recipeID] = error.localizedDescription
            }
        }
        return issues
    }

    // MARK: - iOS Photo Library Export Bridges

    /// Saves a rendered `.mov`/`.mp4` file to the user's iOS Photo Library.
    public static func saveVideoToPhotoLibrary(_ videoURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw OpenStarStudioError.exportFinishFailed("Photo Library add-only permission denied.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoURL)
        }
    }

    /// Saves a rendered high-DPI `OSQR1` QR Preset Card PNG to the user's iOS Photo Library.
    public static func saveQRCardToPhotoLibrary(_ pngData: Data) async throws {
        guard UIImage(data: pngData) != nil else {
            throw OpenStarStudioError.exportFinishFailed("Invalid QR card PNG data.")
        }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw OpenStarStudioError.exportFinishFailed("Photo Library add-only permission denied.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            if let image = UIImage(data: pngData) {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }

    private static func directorySizeBytes(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
