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

    /// Looks in the app bundle, the SwiftPM resource bundle next to the executable
    /// (`swift run`), and the test host. Does not trap when a bundle is absent.
    private static func candidateURLs(named name: String) -> [URL] {
        var urls: [URL] = []
        func appendFlatAndBundle(_ root: URL?, name: String) {
            guard let root else { return }
            urls.append(root.appendingPathComponent("\(name).png"))
            let bundle = root.appendingPathComponent("PodLounge_PodLounge.bundle")
            urls.append(bundle.appendingPathComponent("Contents/Resources/\(name).png"))
            urls.append(bundle.appendingPathComponent("\(name).png"))
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "png") {
            urls.append(url)
        }
        appendFlatAndBundle(Bundle.main.resourceURL, name: name)
        if let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent() {
            appendFlatAndBundle(executableDirectory, name: name)
            let contents = executableDirectory.deletingLastPathComponent()
            urls.append(contents.appendingPathComponent("Resources/\(name).png"))
            appendFlatAndBundle(contents.appendingPathComponent("Resources"), name: name)
        }
        let anchor = Bundle(for: CardArtBundleAnchor.self)
        if let url = anchor.url(forResource: name, withExtension: "png") {
            urls.append(url)
        }
        appendFlatAndBundle(anchor.resourceURL, name: name)
        appendFlatAndBundle(anchor.bundleURL.appendingPathComponent("Contents/Resources"), name: name)
        return urls
    }
}
