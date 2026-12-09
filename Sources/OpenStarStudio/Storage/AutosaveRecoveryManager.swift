import Foundation
import OpenStarCore

/// Metadata describing an unrecovered `.autosave.openstar` snapshot on disk.
public struct AutosaveSnapshotInfo: Sendable, Equatable {
    public var fileURL: URL
    public var modifiedAt: Date
    public var fileSizeBytes: Int64

    public init(fileURL: URL, modifiedAt: Date, fileSizeBytes: Int64) {
        self.fileURL = fileURL
        self.modifiedAt = modifiedAt
        self.fileSizeBytes = fileSizeBytes
    }
}

/// Crash-safe atomic autosave & recovery manager for `.openstar` projects.
/// Writes `.autosave.openstar` atomically alongside `project.openstar` so sudden iOS background
/// termination never loses Multi-Layer edits, keyframes, or timeline cuts.
public final class AutosaveRecoveryManager: @unchecked Sendable {
    public static let autosaveFilename = ".autosave.\(ProjectStore.fileExtension)"

    public let store: ProjectStore
    public let debounceIntervalSeconds: Double

    private let lock = NSLock()
    private var pendingTask: Task<Void, Never>?

    public init(store: ProjectStore = ProjectStore(), debounceIntervalSeconds: Double = 2.0) {
        self.store = store
        self.debounceIntervalSeconds = Swift.max(0.05, debounceIntervalSeconds)
    }

    public static func autosaveURL(in projectDirectory: URL) -> URL {
        projectDirectory.appendingPathComponent(autosaveFilename)
    }

    /// Immediately writes an atomic `.autosave.openstar` checkpoint inside `projectDirectory`.
    @discardableResult
    public func writeAutosaveNow(
        _ project: OpenStarProject,
        in projectDirectory: URL
    ) throws -> URL {
        let url = Self.autosaveURL(in: projectDirectory)
        try store.save(project, to: url, prettyPrinted: false)
        return url
    }

    /// Debounces rapid edits and persists an atomic `.autosave.openstar` checkpoint after `debounceIntervalSeconds`.
    public func scheduleAutosave(
        _ project: OpenStarProject,
        in projectDirectory: URL
    ) {
        let delayNanos = UInt64(debounceIntervalSeconds * 1_000_000_000.0)
        let storeRef = self.store
        let url = Self.autosaveURL(in: projectDirectory)

        lock.lock()
        pendingTask?.cancel()
        pendingTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: delayNanos)
            guard !Task.isCancelled else { return }
            try? storeRef.save(project, to: url, prettyPrinted: false)
        }
        lock.unlock()
    }

    /// Cancels any pending debounced autosave task.
    public func cancelPendingAutosave() {
        lock.lock()
        pendingTask?.cancel()
        pendingTask = nil
        lock.unlock()
    }

    /// Checks whether a valid recovery snapshot exists and is newer than `project.openstar` (or exists alone).
    public func pendingRecoveryInfo(in projectDirectory: URL) -> AutosaveSnapshotInfo? {
        let fm = FileManager.default
        let autoURL = Self.autosaveURL(in: projectDirectory)
        guard fm.fileExists(atPath: autoURL.path),
              let autoAttrs = try? fm.attributesOfItem(atPath: autoURL.path),
              let autoMod = autoAttrs[.modificationDate] as? Date else {
            return nil
        }

        let mainURL = projectDirectory.appendingPathComponent("project.\(ProjectStore.fileExtension)")
        if fm.fileExists(atPath: mainURL.path),
           let mainAttrs = try? fm.attributesOfItem(atPath: mainURL.path),
           let mainMod = mainAttrs[.modificationDate] as? Date,
           autoMod < mainMod {
            return nil
        }

        let size = (autoAttrs[.size] as? NSNumber)?.int64Value ?? 0
        return AutosaveSnapshotInfo(fileURL: autoURL, modifiedAt: autoMod, fileSizeBytes: size)
    }

    /// Loads and validates the pending `.autosave.openstar` snapshot.
    public func recoverAutosave(in projectDirectory: URL) throws -> OpenStarProject {
        let url = Self.autosaveURL(in: projectDirectory)
        return try store.load(from: url)
    }

    /// Deletes `.autosave.openstar` (invoke after a clean manual `saveProject()`).
    public func clearAutosave(in projectDirectory: URL) {
        cancelPendingAutosave()
        let url = Self.autosaveURL(in: projectDirectory)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
