import Foundation

/// Atomic JSON encoder/decoder and `.openstar` file persistence store with schema version checks.
public struct ProjectStore: Sendable {
    public static let fileExtension = "openstar"

    public init() {}

    public func encode(_ project: OpenStarProject, prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        if prettyPrinted {
            formatting.insert(.prettyPrinted)
        }
        encoder.outputFormatting = formatting
        return try encoder.encode(project)
    }

    public func decode(_ data: Data) throws -> OpenStarProject {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let project: OpenStarProject
        do {
            project = try decoder.decode(OpenStarProject.self, from: data)
        } catch {
            throw OpenStarError.corruptProjectData(reason: error.localizedDescription)
        }
        guard project.schemaVersion.isCompatible(with: .current) else {
            throw OpenStarError.unsupportedSchemaVersion(
                found: project.schemaVersion,
                supportedMajor: OpenStarSchemaVersion.current.major
            )
        }
        return project
    }

    public func save(_ project: OpenStarProject, to fileURL: URL, prettyPrinted: Bool = true) throws {
        let data = try encode(project, prettyPrinted: prettyPrinted)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    public func load(from fileURL: URL) throws -> OpenStarProject {
        let data = try Data(contentsOf: fileURL)
        return try decode(data)
    }
}
