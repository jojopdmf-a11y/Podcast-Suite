import Foundation

/// Audio files Import Audio and a Finder drop will copy into TheValet.
/// Same extensions TheRoof advertises, so a drop accepted there still imports.
public enum DepotAudioFiles {
    public static let extensions: Set<String> = [
        "wav", "wave", "aif", "aiff", "mp3", "m4a", "aac", "caf", "flac", "ogg", "wma",
    ]

    public static func isAudio(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    /// Keeps audio files in the order they were given. Directories and other files are left out.
    public static func audioURLs(in urls: [URL]) -> [URL] {
        urls.filter(isAudio)
    }
}
