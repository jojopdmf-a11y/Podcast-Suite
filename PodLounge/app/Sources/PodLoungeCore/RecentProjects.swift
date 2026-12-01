import Foundation

/// Recent Lounge projects, most recent first. Paths only. The app stores this
/// in UserDefaults. Tests pass their own list and never touch the real one.
public struct RecentProjectList: Equatable, Sendable {
    public static let limit = 10
    public static let missingMessage = "That project can't be found."
    public static let defaultsKey = "podlounge.recentProjects"

    public private(set) var paths: [String]

    public init(paths: [String] = []) {
        self.paths = []
        for path in paths.reversed() {
            note(path)
        }
    }

    public init(defaults: UserDefaults, key: String = defaultsKey) {
        self.init(paths: defaults.stringArray(forKey: key) ?? [])
    }

    public func save(to defaults: UserDefaults, key: String = defaultsKey) {
        defaults.set(paths, forKey: key)
    }

    public var urls: [URL] {
        paths.map { URL(fileURLWithPath: $0) }
    }

    public mutating func note(_ path: String) {
        let key = Self.normalize(path)
        guard key.isEmpty == false else { return }
        paths.removeAll { Self.normalize($0) == key }
        paths.insert(key, at: 0)
        if paths.count > Self.limit {
            paths = Array(paths.prefix(Self.limit))
        }
    }

    public mutating func note(url: URL) {
        note(url.path)
    }

    public mutating func remove(_ path: String) {
        let key = Self.normalize(path)
        paths.removeAll { Self.normalize($0) == key }
    }

    public mutating func clear() {
        paths.removeAll()
    }

    /// Drops projects whose folder is gone. The ones that remain stay in order.
    public func hidingMissing(fileExists: (String) -> Bool) -> RecentProjectList {
        var copy = self
        copy.paths = paths.filter { fileExists(Self.normalize($0)) }
        return copy
    }

    /// Nil when the folder is still there. The missing-file message when it is not,
    /// and that path is taken off the list.
    public mutating func rejectIfMissing(path: String, fileExists: (String) -> Bool) -> String? {
        if fileExists(Self.normalize(path)) { return nil }
        remove(path)
        return Self.missingMessage
    }

    public static func normalize(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
}
