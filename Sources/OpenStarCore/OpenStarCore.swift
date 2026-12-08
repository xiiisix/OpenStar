import Foundation

/// Semantic schema version for `.openstar` project files and `OSQR1` preset payloads.
public struct OpenStarSchemaVersion: Sendable, Codable, Hashable, Comparable {
    public static let current = OpenStarSchemaVersion(major: 1, minor: 0, patch: 0)

    public var major: Int
    public var minor: Int
    public var patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var semanticString: String {
        "\(major).\(minor).\(patch)"
    }

    public func isCompatible(with other: OpenStarSchemaVersion) -> Bool {
        major == other.major
    }

    public static func < (lhs: OpenStarSchemaVersion, rhs: OpenStarSchemaVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

/// Errors thrown by OpenStar core validation, serialization, and DAG graph operations.
public enum OpenStarError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedSchemaVersion(found: OpenStarSchemaVersion, supportedMajor: Int)
    case corruptProjectData(reason: String)
    case dagMissingOutputNode(recipeID: RecipeID, outputNodeID: RecipeNodeID)
    case dagDanglingNodeReference(recipeID: RecipeID, fromNodeID: RecipeNodeID, missingTargetID: RecipeNodeID)
    case dagCycleDetected(recipeID: RecipeID, involvedNodeIDs: [RecipeNodeID])
    case missingAssetReference(assetID: AssetID, context: String)
    case missingClip(clipID: ClipID)
    case missingRecipe(recipeID: RecipeID)
    case unbakeTargetNotFound(recipeID: RecipeID, expectedKind: String)
    case multiLayerParentCycle(layerIDs: [LayerID])
    case invalidTimeRange(startSeconds: Double, durationSeconds: Double)
    case invalidEffectParameter(effectID: EffectIdentifier, parameterID: String, reason: String)
    case invalidLayerLimit(count: Int, maxRecommended: Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let found, let supportedMajor):
            return "Unsupported .openstar schema version \(found.semanticString); expected major version \(supportedMajor)."
        case .corruptProjectData(let reason):
            return "Corrupt OpenStar project data: \(reason)"
        case .dagMissingOutputNode(let recipeID, let outputNodeID):
            return "Recipe \(recipeID) references missing output node \(outputNodeID)."
        case .dagDanglingNodeReference(let recipeID, let fromNodeID, let missingTargetID):
            return "Recipe \(recipeID) node \(fromNodeID) references missing node \(missingTargetID)."
        case .dagCycleDetected(let recipeID, let involvedNodeIDs):
            return "Cycle detected in recipe \(recipeID) involving \(involvedNodeIDs.count) node(s)."
        case .missingAssetReference(let assetID, let context):
            return "Missing media asset \(assetID) in \(context)."
        case .missingClip(let clipID):
            return "Timeline clip \(clipID) was not found."
        case .missingRecipe(let recipeID):
            return "Bake recipe \(recipeID) was not found."
        case .unbakeTargetNotFound(let recipeID, let expectedKind):
            return "Recipe \(recipeID) does not contain an editable \(expectedKind) node."
        case .multiLayerParentCycle(let layerIDs):
            return "Cycle detected in multi-layer parenting hierarchy involving \(layerIDs.count) layer(s)."
        case .invalidTimeRange(let startSeconds, let durationSeconds):
            return "Invalid time range (start: \(startSeconds)s, duration: \(durationSeconds)s)."
        case .invalidEffectParameter(let effectID, let parameterID, let reason):
            return "Invalid parameter '\(parameterID)' on effect '\(effectID.rawValue)': \(reason)."
        case .invalidLayerLimit(let count, let maxRecommended):
            return "Layer count \(count) exceeds limit \(maxRecommended)."
        }
    }
}
