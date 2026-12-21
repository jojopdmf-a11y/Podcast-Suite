import AppKit

/// `Bundle(for:)` needs a class. Swift Testing does not use the xctest as `Bundle.main`,
/// so the resource bundle is found from this class's bundle instead.
private final class CardArtBundleAnchor: NSObject {}

enum CardArt {
    static func image(named name: String) -> NSImage? {
        for url in candidateURLs(named: name) {
            if let image = NSImage(contentsOf: url) {
                return image
            }
        }
        return nil
    }

    /// Looks in the app bundle, the SwiftPM resource bundle (`swift test` / `swift run`),
    /// and the source tree. GitHub's `swift test` host is an `.xctest` whose `Bundle.main`
    /// does not contain the executable's resource bundle; that bundle sits beside the
    /// test product, and a clean runner may not nest a copy inside the test bundle.
    /// Does not trap when a bundle is absent.
    private static func candidateURLs(named name: String) -> [URL] {
        var urls: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let path = url.standardizedFileURL.path
            if seen.insert(path).inserted {
                urls.append(url)
            }
        }
        func appendFlatAndBundle(_ root: URL?) {
            guard let root else { return }
            add(root.appendingPathComponent("\(name).png"))
            let bundle = root.appendingPathComponent("PodLounge_PodLounge.bundle")
            add(bundle.appendingPathComponent("Contents/Resources/\(name).png"))
            add(bundle.appendingPathComponent("\(name).png"))
        }
        func walkAncestors(from start: URL?) {
            var current = start
            for _ in 0..<8 {
                guard let url = current else { return }
                appendFlatAndBundle(url)
                appendFlatAndBundle(url.appendingPathComponent("Contents/Resources"))
                let parent = url.deletingLastPathComponent()
                if parent.path == url.path { return }
                current = parent
            }
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "png") {
            add(url)
        }
        appendFlatAndBundle(Bundle.main.resourceURL)
        if let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent() {
            appendFlatAndBundle(executableDirectory)
            let contents = executableDirectory.deletingLastPathComponent()
            add(contents.appendingPathComponent("Resources/\(name).png"))
            appendFlatAndBundle(contents.appendingPathComponent("Resources"))
            walkAncestors(from: executableDirectory)
        }
        let anchor = Bundle(for: CardArtBundleAnchor.self)
        if let url = anchor.url(forResource: name, withExtension: "png") {
            add(url)
        }
        appendFlatAndBundle(anchor.resourceURL)
        appendFlatAndBundle(anchor.bundleURL.appendingPathComponent("Contents/Resources"))
        walkAncestors(from: anchor.bundleURL)
        walkAncestors(from: anchor.resourceURL)
        add(sourceResourceURL(named: name))
        return urls
    }

    /// Checked-in PNG next to this file. `swift test` on a headless runner can
    /// load it when no `.app` has been built. The packaged app finds the bundle copy first.
    private static func sourceResourceURL(named name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/\(name).png")
    }
}
