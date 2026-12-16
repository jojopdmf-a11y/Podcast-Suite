import Foundation

public enum PackageLayout {
    public static let formatVersion = 1
    /// Older projects stored their info here. Still read. New saves use `infoFileName(forPackage:)`.
    public static let manifestFileName = "manifest.json"
    /// New projects. Finder shows the folder as one file.
    public static let pathExtension = "podparlor"
    /// Older projects. They still open. Opening one does not rename or move it.
    public static let legacyPathExtension = "podlounge"
    public static let projectTypeIdentifier = "com.cougarcalc.podparlor.project"
    public static let legacyProjectTypeIdentifier = "com.cougarcalc.podlounge.project"
    /// Used when the folder name sanitizes to nothing.
    public static let fallbackInfoFileName = "Project.json"
    /// New projects. An older project that still has `depot/` is left where it is.
    public static let reservedDirectories = [
        "theValet",
        "theValet/originals",
        "theValet/results",
        "workspaces",
        "recovery",
    ]

    /// `<folder name>.json` for a `.podparlor` or `.podlounge` package.
    /// Strips `/`, `:`, control characters, and leading dots, trims whitespace,
    /// and caps the stem at 100 characters. An empty result is `Project.json`.
    /// Other Unicode is kept.
    public static func infoFileName(forPackage packageURL: URL) -> String {
        infoFileName(forStem: strippingProjectExtension(from: packageURL.lastPathComponent))
    }

    /// True for `.podparlor` and the older `.podlounge` extension.
    public static func isProjectExtension(_ ext: String) -> Bool {
        let lower = ext.lowercased()
        return lower == pathExtension || lower == legacyPathExtension
    }

    /// Removes one trailing `.podparlor` or `.podlounge`. Other dots stay.
    /// `.podparlor` and `.podlounge` themselves become an empty string.
    public static func strippingProjectExtension(from fileName: String) -> String {
        for ext in [pathExtension, legacyPathExtension] {
            let suffix = "." + ext
            if fileName.lowercased().hasSuffix(suffix) {
                return String(fileName.dropLast(suffix.count))
            }
        }
        return fileName
    }

    /// Name shown in Open Recent. `Morning.podparlor` and `Morning.podlounge` both read Morning.
    /// A name like `Show.v2.podparlor` keeps the `.v2`. A blank stem keeps the file name.
    public static func projectMenuTitle(for url: URL) -> String {
        let stem = strippingProjectExtension(from: url.lastPathComponent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.isEmpty || stem == "." || stem == ".." {
            return url.lastPathComponent
        }
        return stem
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

/// Which on-disk folder holds this project's audio.
/// New projects create `theValet`. An existing `depot` folder is used as-is.
/// Nothing is renamed, moved, or deleted.
public enum MediaLayout {
    public static let currentFolder = "theValet"
    public static let legacyFolder = "depot"
    public static let folderNames = [currentFolder, legacyFolder]

    /// `theValet` when that directory exists, otherwise `depot` when that directory exists,
    /// otherwise `theValet` (the name a new project creates).
    public static func folderName(in root: URL) -> String {
        if isDirectory(root.appendingPathComponent(currentFolder)) { return currentFolder }
        if isDirectory(root.appendingPathComponent(legacyFolder)) { return legacyFolder }
        return currentFolder
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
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
    /// Older per-room notepad. Left on disk so nothing already written is lost.
    /// The rooms edit `ProjectManifest.projectNotes` now.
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
    /// Shared notepad for the whole project.
    ///
    /// `nil` means this file has never had the field written (an older project,
    /// or one that has not been saved since shared notes existed). `""` means it
    /// was saved blank, including after the notes were cleared. A saved value is
    /// never rebuilt from the legacy per-room notes.
    public var projectNotes: String? = nil

    /// Text shown in every room. See `ProjectNotes.resolve`.
    public var sharedNotes: String {
        ProjectNotes.resolve(stored: projectNotes, legacy: workspaceSettings)
    }
}

/// One notepad per project. Room order is TheStrip, TheDecks, TheCut, TheRoof.
public enum ProjectNotes: Sendable {
    /// `stored == nil` combines non-empty legacy room notes.
    /// Any saved string, including `""`, is kept as written.
    public static func resolve(stored: String?, legacy: [String: WorkspaceSettings]) -> String {
        if let stored {
            return stored
        }
        return combinedLegacy(legacy)
    }

    /// One non-empty room: that text.
    /// Several rooms with the same text: that text once.
    /// Several rooms with different text: each room's text under its room name.
    public static func combinedLegacy(_ settings: [String: WorkspaceSettings]) -> String {
        let filled: [(label: String, text: String)] = WorkspaceID.allCases.compactMap { id in
            let text = settings[id.rawValue]?.notes ?? ""
            guard text.isEmpty == false else { return nil }
            return (id.title, text)
        }
        if filled.isEmpty {
            return ""
        }
        if filled.count == 1 || filled.allSatisfy({ $0.text == filled[0].text }) {
            return filled[0].text
        }
        return filled.map { "\($0.label)\n\($0.text)" }.joined(separator: "\n\n")
    }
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
            "This project uses package format version \(found). PodParlor opens version \(supported) only and left the folder unchanged."
        case let .malformedManifest(detail):
            "This project file is damaged (\(detail)). PodParlor left the folder unchanged."
        case let .pathEscapesPackage(path):
            "The project points outside its folder (\(path)). PodParlor left the folder unchanged."
        case let .importFailed(detail):
            "Import failed (\(detail)). The project was not changed."
        case let .notAPackage(path):
            "That folder is not a PodParlor project (\(path))."
        case let .destinationExists(path):
            "A file or folder already exists there (\(path))."
        case let .atomicWriteFailed(detail):
            "Could not save this project (\(detail))."
        case let .operationFailed(detail):
            detail
        }
    }
}
