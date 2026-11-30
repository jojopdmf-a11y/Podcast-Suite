import Foundation

public enum PackageLayout {
    public static let formatVersion = 1
    /// Older projects stored their info here. Still read. New saves use `infoFileName(forPackage:)`.
    public static let manifestFileName = "manifest.json"
    public static let pathExtension = "podlounge"
    /// Used when the folder name sanitizes to nothing.
    public static let fallbackInfoFileName = "Project.json"
    public static let reservedDirectories = [
        "depot",
        "depot/originals",
        "depot/results",
        "workspaces",
        "recovery",
    ]

    /// `<folder name>.json` for a `.podlounge` package.
    /// Strips `/`, `:`, control characters, and leading dots, trims whitespace,
    /// and caps the stem at 100 characters. An empty result is `Project.json`.
    /// Other Unicode is kept.
    public static func infoFileName(forPackage packageURL: URL) -> String {
        var stem = packageURL.lastPathComponent
        let suffix = "." + pathExtension
        if stem.lowercased().hasSuffix(suffix) {
            stem.removeLast(suffix.count)
        }
        return infoFileName(forStem: stem)
    }

    /// Same rules as `infoFileName(forPackage:)`, for a folder name that is not yet a URL.
    static func infoFileName(forStem raw: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            if scalar == "/" || scalar == ":" || scalar.value == 0 { continue }
            if CharacterSet.controlCharacters.contains(scalar) { continue }
            kept.append(scalar)
        }
        var text = String(kept).trimmingCharacters(in: .whitespacesAndNewlines)
        text = stripLeadingDots(text)
        if text.count > 100 {
            text = String(text.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
            text = stripLeadingDots(text)
        }
        if text.isEmpty || text == "." || text == ".." {
            return fallbackInfoFileName
        }
        return text + ".json"
    }

    private static func stripLeadingDots(_ raw: String) -> String {
        var text = raw
        while text.hasPrefix(".") {
            text.removeFirst()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}

public struct DepotAsset: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var displayName: String
    public var kind: AssetKind
    /// Package-relative POSIX path. Never absolute, never `..`.
    public var relativePath: String
    public var byteCount: Int64
    public var importedAt: Date
    /// Set for results once a tool can write one. Originals stay nil.
    public var producedBy: String?

    public init(
        id: String,
        displayName: String,
        kind: AssetKind,
        relativePath: String,
        byteCount: Int64,
        importedAt: Date,
        producedBy: String?
    ) {
        self.id = id
        self.displayName = displayName
        self.kind = kind
        self.relativePath = relativePath
        self.byteCount = byteCount
        self.importedAt = importedAt
        self.producedBy = producedBy
    }
}

public struct WorkspaceSettings: Codable, Equatable, Sendable {
    public var notes: String

    public init(notes: String = "") {
        self.notes = notes
    }
}

public struct ProjectManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var projectName: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var selectedAssetID: String?
    public var assets: [DepotAsset]
    public var workspaceSettings: [String: WorkspaceSettings]
}

public enum AssetHealth: Equatable, Sendable {
    case present
    case missing
    case sizeMismatch
}

public enum PackageError: Error, Equatable, LocalizedError {
    case unsupportedFormatVersion(found: Int, supported: Int)
    case malformedManifest(String)
    case pathEscapesPackage(String)
    case importFailed(String)
    case notAPackage(String)
    case destinationExists(String)
    case atomicWriteFailed(String)
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedFormatVersion(found, supported):
            "This project uses package format version \(found). Lounge opens version \(supported) only and left the folder unchanged."
        case let .malformedManifest(detail):
            "This project file is damaged (\(detail)). Lounge left the folder unchanged."
        case let .pathEscapesPackage(path):
            "The project points outside its folder (\(path)). Lounge left the folder unchanged."
        case let .importFailed(detail):
            "Import failed (\(detail)). The project was not changed."
        case let .notAPackage(path):
            "That folder is not a Lounge project (\(path))."
        case let .destinationExists(path):
            "A file or folder already exists there (\(path))."
        case let .atomicWriteFailed(detail):
            "Could not save this project (\(detail))."
        case let .operationFailed(detail):
            detail
        }
    }
}
