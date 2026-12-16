import Foundation

public struct StripperEditableTrack: Identifiable, Equatable, Sendable {
    public var id: String
    public var sourceURL: URL
    public var roleLabel: String
    public var displayName: String

    public init(id: String, sourceURL: URL, roleLabel: String, displayName: String) {
        self.id = id
        self.sourceURL = sourceURL
        self.roleLabel = roleLabel
        self.displayName = displayName
    }
}

public enum StripperChrome: Sendable {
    case standalone
    case lounge
}

public struct StripperFinishedJob: Equatable, Sendable {
    public var outputDirectory: URL
    public var tracks: [URL]
    public var speakersJSON: URL
    public var musicFallback: String?

    public init(outputDirectory: URL, tracks: [URL], speakersJSON: URL, musicFallback: String?) {
        self.outputDirectory = outputDirectory
        self.tracks = tracks
        self.speakersJSON = speakersJSON
        self.musicFallback = musicFallback
    }
}

/// What the Lounge (or the standalone window) asks the shared Stripper screen to do.
@MainActor
public final class StripperLoungeModel: ObservableObject {
    public let chrome: StripperChrome
    /// On-screen suite name for About. Standalone stays ClubPod. Lounge passes its own.
    public let suiteName: String
    @Published public var inputURL: URL?
    @Published public var inputTitle = ""
    @Published public var inputDetail = ""
    @Published public var outsideFolder: URL?
    @Published public var sourceLocked = false
    @Published public var namingRows: [StripperEditableTrack] = []
    @Published public var namingVisible = false
    @Published public var namingMessage: String?
    @Published public var askDiscardNaming = false
    @Published public var activeStagingURL: URL?
    @Published public var pendingSplitIndex = 1
    @Published public var pendingSourceAssetID = ""
    @Published public var pendingSpeakersJSON: URL?
    @Published public var revealURLs: [URL] = []

    public var makeStagingDirectory: (() throws -> URL)?
    public var onImportExternal: ((URL) -> Void)?
    public var onChooseOutsideFolder: (() -> Void)?
    public var onUseDepot: (() -> Void)?
    public var onShowInFinder: (() -> Void)?
    public var onSplitFinished: ((StripperFinishedJob) -> Void)?
    public var onAddToDepot: (() -> Void)?
    public var onDiscardNaming: (() -> Void)?
    public var onRunningChange: ((Bool) -> Void)?
    /// Lounge preview. Nil in the standalone app, so no play button is drawn there.
    public var previewToggle: ((URL) -> Void)?
    public var isPreviewing: ((URL) -> Bool)?
    public var stopPreview: (() -> Void)?
    /// Moves the shared playhead. A playing stem continues from the new time.
    public var previewSeek: ((Double) -> Void)?
    /// Seconds. Nil until the Lounge wires the shared previewer.
    public var previewPlayhead: (() -> Double)?
    /// Bumped when the shared previewer changes, so the play buttons redraw.
    @Published public var previewEpoch = 0
    /// Lounge room bar opens the same Mac and Settings sheets as the standalone header.
    @Published public var macNeedsRequest = 0
    @Published public var settingsRequest = 0

    public init(chrome: StripperChrome, suiteName: String = "ClubPod") {
        self.chrome = chrome
        self.suiteName = suiteName
    }

    /// The Lounge always saves into TheValet, so it does not show a folder picker.
    public static func showsChooseButton(inLounge: Bool) -> Bool {
        inLounge == false
    }

    /// Play buttons exist only in the Lounge, and only when a previewer was supplied.
    public static func showsPreviewButton(chrome: StripperChrome, previewToggleIsSet: Bool) -> Bool {
        chrome == .lounge && previewToggleIsSet
    }

    /// The naming card is names only. Preview lives on the stem lanes.
    public static func showsNamingCardPlayButton(chrome _: StripperChrome) -> Bool {
        false
    }

    public var saveToLabel: String {
        if let outsideFolder {
            return outsideFolder.path
        }
        if chrome == .lounge {
            return "TheValet"
        }
        return ""
    }

    public func requestMacNeeds() {
        macNeedsRequest += 1
    }

    public func requestSettings() {
        settingsRequest += 1
    }
}
