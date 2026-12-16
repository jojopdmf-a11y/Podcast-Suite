import AppKit
import Foundation
import LilLevelerKit
import PodLoungeCore
import PodProducerKit
import PodStripperKit
import UniformTypeIdentifiers

private enum ProjectUTI {
    static let podparlor = UTType(exportedAs: PackageLayout.projectTypeIdentifier, conformingTo: .package)
    static let legacyPodlounge = UTType(importedAs: PackageLayout.legacyProjectTypeIdentifier, conformingTo: .package)
    static let openable: [UTType] = [podparlor, legacyPodlounge, .folder]
}

/// Owns the open `.podparlor` package (or an older `.podlounge` folder) and Lounge navigation.
///
/// Back to Lounge does not stop a take. Quit, closing the window, New, Open,
/// and Open Recent ask first when something is unsaved or a take is still
/// recording. Save or Don't Save stops the take the same way Stop does.
/// Cancel leaves it recording.
@MainActor
final class ProjectSession: ObservableObject {
    @Published var package: ProjectPackage?
    @Published var projectName = ""
    /// Shared project notepad. The same text in every room.
    @Published var projectNotes = ""
    @Published var selectedAssetID: String?
    @Published var activeWorkspace: WorkspaceID?
    @Published var missingAssetIDs: Set<String> = []
    @Published var mismatchedAssetIDs: Set<String> = []
    @Published var alertMessage: String?
    @Published var showAbout = false
    @Published var showThirdPartyNotices = false
    @Published var limiterSettings = LimiterWorkspaceSettings.defaults
    /// True while the Limiter is rendering or copying a result. Depot clicks wait.
    @Published var limiterExporting = false
    /// True while Stripper is splitting. Leaving, New, Open, and depot edits wait.
    @Published var stripperRunning = false
    /// True while Fixer is recording. Leaving does not stop the take.
    @Published var fixerRecording = false
    /// TheCut's timeline. A project with no trimmer.json stays empty.
    @Published var trimmerDocument = TrimmerDocument.empty
    /// True while TheCut is writing a mix. Depot clicks wait.
    @Published var trimmerExporting = false
    /// Last format, bit depth, and MP3 bitrate chosen on TheCut's export sheet.
    var trimmerExportChoices = TrimmerExportChoices.standard
    /// Bumps when the mixer settings change so Save can light up.
    @Published private(set) var fixerRevision = 0
    /// Open Recent, newest first. Missing folders are left off.
    @Published private(set) var recentProjectURLs: [URL] = []
    let fixer = ProducerLoungeModel(suiteName: ClubPodNaming.product)
    private let deckNoise = DeckNoiseCoordinator()

    var navigationLocked: Bool { limiterExporting || stripperRunning || fixerRecording || trimmerExporting }
    /// New and Open wait out a split or an export. A recording take does not use this lock.
    var canSwitchProject: Bool { limiterExporting == false && stripperRunning == false && trimmerExporting == false }

    /// Set by the Limiter workspace so leaving the card stops playback.
    var endLimiterPlayback: (() -> Void)?
    /// Set by TheCut so leaving the room, or starting a depot preview, stops playback.
    var endTrimmerPlayback: (() -> Void)?
    /// Stops Limiter transport without unloading the file. Depot preview calls this.
    var stopLimiterPlayback: (() -> Void)?
    let depotPlayer = DepotPreviewPlayer()

    private var recentList = RecentProjectList()
    private var recentDefaults: UserDefaults?
    private var promptingClose = false
    private var promptingStripperLeave = false
    private var unaddedStripperSplit: PendingStripperSplit?
    /// Unit tests pass the button the user would have pressed. Nil uses the dialog.
    var stripperLeaveChoiceForTesting: (() -> StripperLeaveChoice)?
    private var savedName = ""
    private var savedProjectNotes = ""
    /// Manifest field last loaded or saved. Nil means the file omitted `projectNotes`.
    private var savedProjectNotesField: String?
    private var savedSelection: String?
    private var savedLimiterSettings = LimiterWorkspaceSettings.defaults
    private var savedTrimmer = TrimmerDocument.empty
    private var savedFixerJSON = Data()
    /// Display names last written (or loaded). A rename marks the project unsaved.
    private var savedAssetNames: [String: String] = [:]

    init(recentDefaults: UserDefaults = .standard) {
        self.recentDefaults = recentDefaults
        recentList = RecentProjectList(defaults: recentDefaults)
        storeRecents()
        fixer.onRecordingChange = { [weak self] recording in
            self?.fixerRecording = recording
        }
        fixer.onParametersSynced = { [weak self] in
            guard let self else { return }
            self.fixerRevision += 1
            self.deckNoise.sync(model: self.fixer, projectRoot: self.package?.rootURL)
        }
        fixer.onStructureChanged = { [weak self] in
            guard let self else { return }
            self.persistFixerSession()
            self.deckNoise.sync(model: self.fixer, projectRoot: self.package?.rootURL)
        }
        fixer.prepareForExport = { [weak self] report in
            guard let self else { return }
            try await self.deckNoise.waitForExport(model: self.fixer, projectRoot: self.package?.rootURL, report: report)
        }
        fixer.onTakesReady = { [weak self] urls in
            self?.absorbFixerTakes(urls)
        }
        fixer.onExportReady = { [weak self] folder in
            self?.absorbFixerExport(folder: folder)
        }
        fixer.onAddSelected = { [weak self] in
            self?.addSelectedDepotToFixer()
        }
        fixer.onImportURLs = { [weak self] urls in
            self?.importFixerURLs(urls)
        }
        fixer.onPlaybackWillStart = { [weak self] in
            self?.stopDepotPlayback()
        }
    }

    var isDirty: Bool {
        projectName != savedName
            || projectNotes != savedProjectNotes
            || selectedAssetID != savedSelection
            || limiterSettings != savedLimiterSettings
            || trimmerDocument != savedTrimmer
            || assetDisplayNames != savedAssetNames
            || (package != nil && fixer.encodedDocument() != savedFixerJSON)
    }

    private var assetDisplayNames: [String: String] {
        Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0.displayName) })
    }

    var assets: [DepotAsset] {
        package?.manifest.assets ?? []
    }

    func health(of asset: DepotAsset) -> AssetHealth {
        if missingAssetIDs.contains(asset.id) { return .missing }
        if mismatchedAssetIDs.contains(asset.id) { return .sizeMismatch }
        return .present
    }

    func select(_ asset: DepotAsset) {
        guard !navigationLocked else { return }
        selectedAssetID = asset.id
    }

    /// Plays the depot file as stored. A second file, or the same file again, stops the first.
    func toggleDepotPlayback(_ asset: DepotAsset) {
        guard !navigationLocked else { return }
        if depotPlayer.playingAssetID == asset.id {
            depotPlayer.stop()
            return
        }
        guard health(of: asset) == .present,
              let package,
              let url = try? package.resolvedURL(for: asset)
        else {
            stopDepotPlayback()
            alertMessage = "That file in TheValet can't be played."
            return
        }
        endTrimmerPlayback?()
        stopLimiterPlayback?()
        do {
            try depotPlayer.play(assetID: asset.id, url: url)
        } catch {
            stopDepotPlayback()
            alertMessage = error.localizedDescription
        }
    }

    func stopDepotPlayback() {
        depotPlayer.stopAndResetPlayhead()
    }

    /// TheStrip source or stem. The same player as a Valet row, so only one preview runs.
    /// Pausing keeps the shared playhead. The next play starts there.
    func toggleStripperPreview(_ url: URL) {
        guard !navigationLocked else { return }
        let key = DepotPreviewPlayer.key(for: url)
        if depotPlayer.playingAssetID == key {
            depotPlayer.pauseKeepingPlayhead()
            return
        }
        endTrimmerPlayback?()
        stopLimiterPlayback?()
        do {
            try depotPlayer.play(key: key, url: url)
        } catch {
            stopDepotPlayback()
            alertMessage = error.localizedDescription
        }
    }

    func isStripperPreviewing(_ url: URL) -> Bool {
        depotPlayer.playingAssetID == DepotPreviewPlayer.key(for: url)
    }

    /// TheStrip reports that a split started or finished. Starting one stops preview.
    func noteStripperRunning(_ running: Bool) {
        if running {
            stopDepotPlayback()
        }
        stripperRunning = running
    }

    /// Opens a card. Ignored while a Limiter export is still writing.
    func openWorkspace(_ workspace: WorkspaceID) {
        guard !navigationLocked else { return }
        if workspace != activeWorkspace {
            guard confirmUnaddedStripperLeave() else { return }
        }
        activeWorkspace = workspace
    }

    func newProject() {
        guard canSwitchProject else { return }
        guard confirmClose(kind: .switchProject) else { return }
        presentNewPanel()
    }

    func openProject() {
        guard canSwitchProject else { return }
        guard confirmClose(kind: .switchProject) else { return }
        presentOpenPanel()
    }

    func openRecent(_ url: URL) {
        guard canSwitchProject else { return }
        guard confirmClose(kind: .switchProject) else { return }
        if let message = recentList.rejectIfMissing(path: url.path, fileExists: fileExists) {
            persistRecents()
            alertMessage = message
            return
        }
        openLocatedProject(from: url)
    }

    /// Finder double-click, or a project dropped on the app. Opens the first
    /// package it recognizes. Does not rename, move, or convert the folder.
    func openExternalDocuments(_ urls: [URL]) {
        guard canSwitchProject else {
            alertMessage = "Wait until the current job finishes, then open the project from File."
            return
        }
        guard confirmClose(kind: .switchProject) else { return }
        let match = urls.first { ProjectPackage.locateRoot(from: $0) != nil } ?? urls.first
        guard let match else { return }
        openLocatedProject(from: match)
    }

    func clearRecentProjects() {
        recentList.clear()
        persistRecents()
    }

    func refreshRecentProjects() {
        storeRecents()
    }

    /// Quit, including from the Dock. A clean idle project quits with no alert.
    func allowQuit() -> Bool {
        let ok = confirmClose(kind: .quit)
        if ok { deckNoise.projectClosing(projectRoot: package?.rootURL) }
        return ok
    }

    /// Red close button. Cancel leaves the window open.
    func allowWindowClose() -> Bool {
        let ok = confirmClose(kind: .closeWindow)
        if ok { deckNoise.projectClosing(projectRoot: package?.rootURL) }
        return ok
    }

    func saveShowingError() {
        do {
            try save()
        } catch {
            report(error)
        }
    }

    func save() throws {
        guard let package else {
            throw PackageError.operationFailed("Create or open a project before saving.")
        }
        applyMetadata(to: package)
        try writeSideFiles(to: package)
        try package.save()
        markClean()
        missingAssetIDs = package.missingAssetIDs
        mismatchedAssetIDs = package.mismatchedAssetIDs
    }

    func saveAs() {
        if UITestMode.enabled {
            alertMessage = "UI test does not use Save As."
            return
        }
        guard !navigationLocked else { return }
        guard package != nil else {
            presentNewPanel()
            return
        }
        guard confirmUnaddedStripperLeave() else { return }
        let panel = NSSavePanel()
        panel.title = "Save PodParlor Project As"
        panel.prompt = "Save As"
        let suggested = package?.rootURL.lastPathComponent ?? "Project"
        configureProjectSavePanel(panel, suggestedName: suggested)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let folder = ProjectPackage.directoryURL(forPickedURL: url)
        guard let package else { return }
        do {
            applyMetadata(to: package)
            let copy = try package.saveAs(to: folder)
            do {
                try writeSideFiles(to: copy)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
            // The copy's info file is named after the new folder (`Name.json`).
            // Save As does not change the original package. The name typed in
            // the Save As box becomes the project name at the top of the Lounge.
            copy.manifest.projectName = folder.deletingPathExtension().lastPathComponent
            do {
                try copy.save()
            } catch {
                report(error)
            }
            adopt(copy)
            noteRecent(copy.rootURL)
        } catch {
            report(error)
        }
    }

    func importAudio() {
        guard !navigationLocked else { return }
        guard package != nil else {
            alertMessage = "Create or open a project before importing audio."
            return
        }
        if UITestMode.enabled {
            guard let raw = UITestMode.argument("-UITestImport") else {
                alertMessage = "UI test import path is missing."
                return
            }
            let urls = raw.split(separator: ",").map { URL(fileURLWithPath: String($0)) }
            importAudio(urls: urls)
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Import Audio"
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.message = "Choose one or more files. A copy of each is stored in the project. The originals are left where they are."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importAudio(urls: panel.urls)
    }

    /// Asks for a new display name. The audio file on disk is not renamed or rewritten.
    /// Disabled while TheDecks is recording (and while a split or export holds the depot).
    func promptRename(_ asset: DepotAsset) {
        if UITestMode.enabled { return }
        guard !navigationLocked else { return }
        guard package != nil else { return }
        selectedAssetID = asset.id
        let alert = NSAlert()
        alert.messageText = "Rename \u{201C}\(asset.displayName)\u{201D}"
        alert.informativeText = "This changes the name in the project list. The audio file stays where it is. Save Project keeps the new name."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = asset.displayName
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        applyRename(id: asset.id, to: field.stringValue)
    }

    /// Writes the trimmed name onto the project list. Empty names and `/` or `:` are refused.
    func applyRename(id: String, to raw: String) {
        guard !navigationLocked else { return }
        guard let package else { return }
        guard let previous = package.manifest.assets.first(where: { $0.id == id })?.displayName else {
            return
        }
        do {
            let outcome = try package.renameDisplayName(id: id, to: raw)
            guard outcome.displayName != previous else { return }
            // A TheDecks strip follows only while it still shows the depot's default
            // label (extension dropped, underscores as spaces, long names shortened).
            // A strip the user renamed in TheDecks keeps that name.
            fixer.followDepotDisplayName(assetID: id, from: previous, to: outcome.displayName)
            objectWillChange.send()
            if outcome.warnsDuplicate {
                alertMessage = "Another item in TheValet is already named \u{201C}\(outcome.displayName).\u{201D} Both names are kept."
            }
        } catch DepotRenameError.emptyName {
            alertMessage = "Enter a name. The old name was kept."
        } catch DepotRenameError.illegalCharacter {
            alertMessage = "A name can't include / or :. The old name was kept."
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// Asks first, then removes the file from the depot and saves the project.
    func deleteAsset(_ asset: DepotAsset) {
        if UITestMode.enabled { return }
        guard !navigationLocked else { return }
        guard let package else { return }
        let alert = NSAlert()
        alert.messageText = "Delete \u{201C}\(asset.displayName)\u{201D} from this project?"
        alert.informativeText = "The copy inside the project is deleted and the project is saved. Your original file outside the project is not touched. This can't be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if depotPlayer.playingAssetID == asset.id {
            stopDepotPlayback()
        }
        do {
            applyMetadata(to: package)
            try writeSideFiles(to: package)
            try package.removeAsset(id: asset.id)
            adopt(package, keepWorkspace: true)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// Navigation only. Stops Limiter playback. Does not delete depot audio.
    /// While Fixer is recording this returns without calling Stop.
    func leaveWorkspace() {
        guard fixer.requestLeave() else { return }
        guard !navigationLocked else { return }
        guard confirmUnaddedStripperLeave() else { return }
        stopDepotPlayback()
        if activeWorkspace == .limiter {
            endLimiterPlayback?()
        }
        if activeWorkspace == .trimmer {
            endTrimmerPlayback?()
        }
        activeWorkspace = nil
    }

    /// Copies a rendered cut into the depot and selects it. The source file is only read.
    @discardableResult
    func importTrimmerResult(from url: URL, displayName: String) throws -> DepotAsset {
        guard let package else {
            throw PackageError.operationFailed("Create or open a project before saving a result.")
        }
        applyMetadata(to: package)
        try writeSideFiles(to: package)
        let asset = try package.importResult(
            from: url,
            producedBy: "trimmer",
            displayName: displayName,
            select: true
        )
        adopt(package, keepWorkspace: true)
        return asset
    }

    /// Renders nothing itself. The Limiter workspace passes a finished file.
    /// The original depot bytes are not rewritten, and the selection stays on
    /// the file that was leveled.
    @discardableResult
    func importLimiterResult(from url: URL, displayName: String) throws -> DepotAsset {
        guard let package else {
            throw PackageError.operationFailed("Create or open a project before saving a result.")
        }
        applyMetadata(to: package)
        try writeSideFiles(to: package)
        let asset = try package.importResult(
            from: url,
            producedBy: "limiter",
            displayName: displayName,
            select: false
        )
        adopt(package, keepWorkspace: true)
        return asset
    }

    /// Drop or choose on the Stripper screen. An outside file is copied in as an
    /// original and selected. A file already in the depot is only selected.
    /// Neither path starts a split.
    func importStripperSource(_ url: URL) {
        guard !navigationLocked else { return }
        guard package != nil else {
            alertMessage = "Create or open a project before importing audio."
            return
        }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        if let asset = assets.first(where: { asset in
            guard let stored = try? package?.resolvedURL(for: asset) else { return false }
            return stored.standardizedFileURL.resolvingSymlinksInPath() == resolved
        }) {
            selectedAssetID = asset.id
            return
        }
        importFiles([url])
    }

    func chooseStripperOutsideFolder(_ model: StripperLoungeModel) {
        guard !navigationLocked else { return }
        if UITestMode.enabled {
            if let raw = UITestMode.argument("-UITestStripperOutside") {
                model.outsideFolder = URL(fileURLWithPath: raw, isDirectory: true)
            }
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Extra Copy Folder"
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "Tracks are always added to TheValet. This folder also gets a copy."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.outsideFolder = url
    }

    func presentStripperNaming(_ job: StripperFinishedJob, model: StripperLoungeModel) {
        guard let sourceID = selectedAssetID,
              let source = assets.first(where: { $0.id == sourceID })
        else { return }
        let index = StripperNaming.nextSplitIndex(
            sourceAssetID: sourceID,
            groups: package?.readStripperGroups() ?? []
        )
        let drafts = StripperNaming.drafts(
            sourceDisplayName: source.displayName,
            splitIndex: index,
            tracks: job.tracks
        )
        model.pendingSplitIndex = index
        model.pendingSourceAssetID = sourceID
        model.pendingSpeakersJSON = job.speakersJSON
        model.namingRows = drafts.map {
            StripperEditableTrack(
                id: $0.id,
                sourceURL: $0.sourceURL,
                roleLabel: $0.roleLabel,
                displayName: $0.displayName
            )
        }
        model.namingMessage = nil
        model.namingVisible = true
        model.revealURLs = job.tracks
    }

    func addStripperTracks(_ model: StripperLoungeModel) {
        guard let package else {
            model.namingMessage = "Create or open a project before adding tracks."
            return
        }
        let sourceID = model.pendingSourceAssetID
        guard sourceID.isEmpty == false, let speakersJSON = model.pendingSpeakersJSON else {
            model.namingMessage = "This split is missing its tracks."
            return
        }
        do {
            applyMetadata(to: package)
            try writeSideFiles(to: package)
            let tracks = model.namingRows.map {
                StripperTrackImport(sourceURL: $0.sourceURL, displayName: $0.displayName)
            }
            let outcome = try package.importStripperGroup(
                tracks: tracks,
                speakersJSON: speakersJSON,
                sourceAssetID: sourceID,
                splitIndex: model.pendingSplitIndex,
                outsideDirectory: model.outsideFolder
            )
            if let staging = model.activeStagingURL {
                package.removeOwnedStripperStaging(staging)
            }
        model.activeStagingURL = nil
        model.namingVisible = false
        model.namingRows = []
        model.namingMessage = nil
        stopDepotPlayback()
        model.revealURLs = outcome.assets.compactMap { try? package.resolvedURL(for: $0) }
            adopt(package, keepWorkspace: true)
            if let warning = outcome.outsideCopyWarning {
                alertMessage = warning
            }
        } catch {
            model.namingMessage = error.localizedDescription
        }
    }

    func discardStripperNaming(_ model: StripperLoungeModel) {
        stopDepotPlayback()
        if let package, let staging = model.activeStagingURL {
            package.removeOwnedStripperStaging(staging)
        }
        model.activeStagingURL = nil
        model.namingVisible = false
        model.namingRows = []
        model.namingMessage = nil
        model.revealURLs = []
        model.askDiscardNaming = false
    }

    func setUnaddedStripperSplit(
        sourceName: String,
        trackCount: Int,
        add: @escaping () -> Bool,
        discard: @escaping () -> Void
    ) {
        unaddedStripperSplit = PendingStripperSplit(
            sourceName: sourceName,
            trackCount: trackCount,
            add: add,
            discard: discard
        )
    }

    func clearUnaddedStripperSplit() {
        unaddedStripperSplit = nil
    }

    /// Add, discard, or stay. Cancel leaves TheStrip as it is.
    /// The naming card's Close button does not come through here, so it keeps its own discard dialog.
    @discardableResult
    func confirmUnaddedStripperLeave() -> Bool {
        guard let pending = unaddedStripperSplit, pending.trackCount > 0 else { return true }
        guard activeWorkspace == .stripper else { return true }
        guard StripperLeaveCopy.shouldPrompt(inStripper: true, trackCount: pending.trackCount) else { return true }
        if promptingStripperLeave { return false }
        promptingStripperLeave = true
        defer { promptingStripperLeave = false }
        let choice = askUnaddedStripperLeave(pending)
        var ticket = StripperLeaveTicket()
        guard let plan = ticket.resolve(choice) else { return false }
        let proceed = StripperLeave.apply(plan, add: pending.add, discard: pending.discard)
        if proceed {
            unaddedStripperSplit = nil
        }
        return proceed
    }

    private func askUnaddedStripperLeave(_ pending: PendingStripperSplit) -> StripperLeaveChoice {
        if let stripperLeaveChoiceForTesting {
            return stripperLeaveChoiceForTesting()
        }
        if UITestMode.enabled {
            return .leaveWithoutAdding
        }
        return StripperLeavePrompt.ask(sourceName: pending.sourceName, trackCount: pending.trackCount)
    }

    func revealStripperFinder(_ model: StripperLoungeModel) {
        if UITestMode.enabled { return }
        let urls = model.revealURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard urls.isEmpty == false else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func sweepAbandonedStripperStaging(keeping: URL?) {
        guard let package else { return }
        let root = package.rootURL.appendingPathComponent("recovery/stripper-jobs", isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return
        }
        let keep = keeping?.standardizedFileURL.resolvingSymlinksInPath().path
        for item in items {
            if item.standardizedFileURL.resolvingSymlinksInPath().path == keep { continue }
            package.removeOwnedStripperStaging(item)
        }
    }

    /// Copies the stored depot file out. The project and its audio are not changed.
    func exportCopy(of asset: DepotAsset) {
        if UITestMode.enabled {
            alertMessage = "UI test does not use Save a Copy."
            return
        }
        guard !navigationLocked else { return }
        guard health(of: asset) != .missing, let package else { return }
        let panel = NSSavePanel()
        panel.title = "Save a Copy"
        panel.prompt = "Save a Copy"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = ProjectPackage.exportCopySuggestedName(
            displayName: asset.displayName,
            relativePath: asset.relativePath
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try package.exportCopy(of: asset, to: url)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// Reveals the stored depot file. This is a user action, so Finder may open.
    func showInFinder(_ asset: DepotAsset) {
        if UITestMode.enabled { return }
        guard !navigationLocked else { return }
        guard health(of: asset) != .missing, let package else { return }
        guard let url = try? package.resolvedURL(for: asset) else { return }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Private

    @discardableResult
    private func presentNewPanel() -> Bool {
        if UITestMode.enabled {
            guard let path = UITestMode.argument("-UITestProject") else {
                alertMessage = "UI test project path is missing."
                return false
            }
            let folder = ProjectPackage.directoryURL(forPickedURL: URL(fileURLWithPath: path))
            let name = folder.deletingPathExtension().lastPathComponent
            do {
                let created = try ProjectPackage.create(at: folder, name: name)
                adopt(created)
                noteRecent(created.rootURL)
                return true
            } catch {
                report(error)
                return false
            }
        }
        let panel = NSSavePanel()
        panel.title = "New PodParlor Project"
        panel.prompt = "Create"
        configureProjectSavePanel(panel, suggestedName: "Untitled Project")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        let folder = ProjectPackage.directoryURL(forPickedURL: url)
        let name = folder.deletingPathExtension().lastPathComponent
        do {
            let created = try ProjectPackage.create(at: folder, name: name)
            adopt(created)
            noteRecent(created.rootURL)
            return true
        } catch {
            report(error)
            return false
        }
    }

    private func presentOpenPanel() {
        if UITestMode.enabled {
            alertMessage = "UI test does not use Open."
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Open PodParlor Project"
        panel.prompt = "Open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = ProjectUTI.openable
        panel.allowsOtherFileTypes = false
        panel.message = "Choose a PodParlor project."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Looks only at a folder's own info file: `<Name>.json`, then legacy
        // `manifest.json`, then a single renamed file. Opening does not write,
        // and it does not rename a `.podlounge` project to `.podparlor`.
        openLocatedProject(from: url)
    }

    /// `.podparlor` for a new name. An existing `.podparlor` or `.podlounge` name is kept by `directoryURL`.
    private func configureProjectSavePanel(_ panel: NSSavePanel, suggestedName: String) {
        panel.nameFieldStringValue = PackageLayout.strippingProjectExtension(from: suggestedName)
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [ProjectUTI.podparlor]
        panel.allowsOtherFileTypes = false
    }

    /// Opens whatever package contains `url`. Does not rename, move, or convert it.
    private func openLocatedProject(from url: URL) {
        guard let root = ProjectPackage.locateRoot(from: url) else {
            alertMessage = "That folder is not a PodParlor project."
            return
        }
        do {
            let opened = try ProjectPackage.open(at: root)
            adopt(opened)
            noteRecent(opened.rootURL)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// Copies audio into the depot. The Import Audio picker and a Finder drop on
    /// TheValet both call this. Non-audio URLs are skipped. The last file copied
    /// stays selected. One bad file does not stop the rest.
    @discardableResult
    func importAudio(urls: [URL]) -> [DepotAsset] {
        guard !navigationLocked else { return [] }
        guard package != nil else {
            alertMessage = "Create or open a project before importing audio."
            return []
        }
        let audio = DepotAudioFiles.audioURLs(in: urls)
        if audio.isEmpty {
            if urls.isEmpty == false {
                alertMessage = "Those files are not audio. Nothing was added to TheValet."
            }
            return []
        }
        return importFiles(audio)
    }

    /// Finder drop onto TheCut or TheRoof. New audio uses `importAudio(urls:)`.
    /// A file already in the project is selected instead of copied again, then
    /// the room loads that selection.
    @discardableResult
    func importFinderAudio(_ urls: [URL]) -> [DepotAsset] {
        guard !navigationLocked else { return [] }
        guard let package else {
            alertMessage = "Create or open a project before importing audio."
            return []
        }
        let audio = DepotAudioFiles.audioURLs(in: urls)
        if audio.isEmpty {
            if urls.isEmpty == false {
                alertMessage = "Those files are not audio. Nothing was added to TheValet."
            }
            return []
        }
        var result: [DepotAsset] = []
        for url in audio {
            if let asset = depotAsset(matching: url, in: package) {
                result.append(asset)
                continue
            }
            result.append(contentsOf: importAudio(urls: [url]))
        }
        if let last = result.last {
            selectedAssetID = last.id
            package.manifest.selectedAssetID = last.id
        }
        return result
    }

    /// Imports each chosen file in turn. One bad file does not stop the rest;
    /// any failures are listed by file name afterwards.
    @discardableResult
    private func importFiles(_ urls: [URL]) -> [DepotAsset] {
        guard let package else { return [] }
        applyMetadata(to: package)
        try? writeSideFiles(to: package)
        var failures: [String] = []
        var imported: [DepotAsset] = []
        for url in urls {
            do {
                let asset = try package.importMedia(from: url, kind: .original, producedBy: nil, select: true)
                imported.append(asset)
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if imported.isEmpty == false {
            adopt(package, keepWorkspace: true)
        }
        if !failures.isEmpty {
            let header = failures.count == 1 ? "1 file could not be imported:" : "\(failures.count) files could not be imported:"
            alertMessage = ([header] + failures).joined(separator: "\n")
        }
        return imported
    }

    private func report(_ error: Error) {
        if error.localizedDescription == ProjectPackage.nestedProjectMessage {
            let alert = NSAlert()
            alert.messageText = ProjectPackage.nestedProjectMessage
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }
        alertMessage = error.localizedDescription
    }

    private func applyMetadata(to package: ProjectPackage) {
        let trimmed = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        package.manifest.projectName = trimmed.isEmpty ? "Untitled Project" : trimmed
        projectName = package.manifest.projectName
        package.manifest.selectedAssetID = selectedAssetID
        // Write the field even when the text is empty, so a cleared notepad is
        // distinct from a file that has never stored shared notes. Legacy
        // per-room notes stay as they are.
        package.manifest.projectNotes = projectNotes
    }

    private func adopt(_ package: ProjectPackage, keepWorkspace: Bool = false) {
        let rootChanged = self.package?.rootURL != package.rootURL
        if rootChanged {
            deckNoise.projectClosing(projectRoot: self.package?.rootURL)
        }
        let workspace = keepWorkspace ? activeWorkspace : nil
        if activeWorkspace == .limiter, workspace != .limiter {
            endLimiterPlayback?()
        }
        self.package = package
        projectName = package.manifest.projectName
        // Opening does not write and does not mark the project unsaved.
        // A missing projectNotes field is filled in here from legacy room notes.
        // The next Save writes that text, including when it is empty.
        projectNotes = package.manifest.sharedNotes
        selectedAssetID = package.manifest.selectedAssetID
        limiterSettings = package.readLimiterSettings()
        trimmerDocument = package.readTrimmerDocument()
        missingAssetIDs = package.missingAssetIDs
        mismatchedAssetIDs = package.mismatchedAssetIDs
        activeWorkspace = workspace
        fixer.setRecordDirectory(package.producerRecoveryURL)
        if rootChanged {
            try? FileManager.default.createDirectory(at: package.producerRecoveryURL, withIntermediateDirectories: true)
            fixer.restore(data: package.readProducerSession()) { id in
                guard let asset = package.manifest.assets.first(where: { $0.id == id }) else { return nil }
                guard package.health(of: asset) == .present else { return nil }
                return try? package.resolvedURL(for: asset)
            }
        }
        markClean()
        if rootChanged {
            stopDepotPlayback()
        } else if let playing = depotPlayer.playingAssetID,
                  DepotPreviewPlayer.isAssetKey(playing),
                  assets.contains(where: { $0.id == playing }) == false {
            stopDepotPlayback()
        }
    }

    private func markClean() {
        savedName = projectName
        savedProjectNotes = projectNotes
        savedProjectNotesField = package?.manifest.projectNotes
        savedSelection = selectedAssetID
        savedLimiterSettings = limiterSettings
        savedTrimmer = trimmerDocument
        savedFixerJSON = fixer.encodedDocument()
        savedAssetNames = assetDisplayNames
    }

    /// Writes TheDecks now, so a removed track does not come back when the project is opened again.
    private func persistFixerSession() {
        guard let package else { return }
        let data = fixer.encodedDocument()
        guard (try? package.writeProducerSession(data)) != nil else { return }
        savedFixerJSON = data
    }

    private func writeSideFiles(to package: ProjectPackage) throws {
        try package.writeLimiterSettings(limiterSettings)
        try package.writeTrimmerDocument(trimmerDocument)
        try package.writeProducerSession(fixer.encodedDocument())
    }

    func addSelectedDepotToFixer() {
        guard !navigationLocked else { return }
        guard let id = selectedAssetID else {
            alertMessage = "Select a file in TheValet to add."
            return
        }
        importValetAsset(id)
    }

    /// Dropped Valet row. Same add as Add Selected, for this file rather than the selection.
    func addDepotAssetToFixer(_ assetID: String) {
        guard !navigationLocked else { return }
        guard DeckDepotDrop.canAdd(assetID: assetID, isRecording: false) else { return }
        importValetAsset(assetID)
    }

    private func importValetAsset(_ assetID: String) {
        guard let package else {
            alertMessage = "Create or open a project before adding audio."
            return
        }
        guard let asset = assets.first(where: { $0.id == assetID }) else {
            alertMessage = "That file is missing from TheValet."
            return
        }
        guard health(of: asset) == .present, let url = try? package.resolvedURL(for: asset) else {
            alertMessage = "That file is missing from TheValet."
            return
        }
        fixer.importDepotFiles(
            [ProducerDepotFile(url: url, assetID: asset.id, displayName: asset.displayName)],
            append: fixer.hasSession
        )
    }

    /// Copies dropped audio into the depot, then puts those copies on the mixer.
    /// A `_speakers` folder is copied the same way. A mix sidecar is settings only.
    func importFixerURLs(_ urls: [URL]) {
        guard !navigationLocked else { return }
        guard let package else {
            alertMessage = "Create or open a project before adding audio."
            return
        }
        let fm = FileManager.default
        var audio: [URL] = []
        var mix: URL?
        for url in urls {
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let found = ProducerFolderScan.audioAndMix(in: url)
                audio.append(contentsOf: found.audio)
                if mix == nil { mix = found.mix }
            } else if ProducerFolderScan.isMixFile(url) {
                if mix == nil { mix = url }
            } else {
                audio.append(url)
            }
        }
        var labeled: [ProducerDepotFile] = []
        var failures: [String] = []
        for url in audio {
            if let existing = depotAsset(matching: url, in: package) {
                if let resolved = try? package.resolvedURL(for: existing) {
                    labeled.append(ProducerDepotFile(url: resolved, assetID: existing.id, displayName: existing.displayName))
                }
                continue
            }
            do {
                let asset = try package.importMedia(from: url, kind: .original, producedBy: nil, select: false)
                let resolved = try package.resolvedURL(for: asset)
                labeled.append(ProducerDepotFile(url: resolved, assetID: asset.id, displayName: asset.displayName))
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !labeled.isEmpty {
            fixer.importDepotFiles(labeled, append: fixer.hasSession)
            objectWillChange.send()
        }
        if let mix, fixer.hasSession {
            fixer.applyMixFile(mix)
        } else if mix != nil, labeled.isEmpty {
            alertMessage = "Add the audio first. A mix file is settings only and does not contain the recording."
        }
        if !failures.isEmpty {
            let header = failures.count == 1 ? "1 file could not be imported:" : "\(failures.count) files could not be imported:"
            alertMessage = ([header] + failures).joined(separator: "\n")
        }
    }

    private func absorbFixerTakes(_ urls: [URL]) {
        guard let package else { return }
        let selected = selectedAssetID
        for url in urls {
            let display = url.deletingPathExtension().lastPathComponent
            do {
                let asset = try package.adoptRecoveredResult(from: url, displayName: display, producedBy: "fixer")
                if let resolved = try? package.resolvedURL(for: asset) {
                    fixer.retargetTake(from: url, to: resolved, assetID: asset.id)
                }
            } catch {
                alertMessage = error.localizedDescription
            }
        }
        package.manifest.selectedAssetID = selected
        selectedAssetID = selected
        if (try? package.writeProducerSession(fixer.encodedDocument())) != nil {
            savedFixerJSON = fixer.encodedDocument()
        }
        objectWillChange.send()
    }

    private func absorbFixerExport(folder: URL) {
        guard let package else { return }
        let selected = selectedAssetID
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let audioExt: Set<String> = ["wav", "aiff", "aif", "mp3", "m4a", "caf", "aac"]
        let recovery = package.rootURL.appendingPathComponent("recovery").standardizedFileURL.resolvingSymlinksInPath().path
        for file in files where audioExt.contains(file.pathExtension.lowercased()) {
            let display = file.deletingPathExtension().lastPathComponent
            let path = file.standardizedFileURL.resolvingSymlinksInPath().path
            do {
                if path.hasPrefix(recovery + "/") {
                    _ = try package.adoptRecoveredResult(from: file, displayName: display, producedBy: "fixer")
                } else {
                    _ = try package.importResult(from: file, producedBy: "fixer", displayName: display, select: false)
                }
            } catch {
                alertMessage = error.localizedDescription
            }
        }
        package.manifest.selectedAssetID = selected
        selectedAssetID = selected
        if (try? package.writeProducerSession(fixer.encodedDocument())) != nil {
            savedFixerJSON = fixer.encodedDocument()
        }
        objectWillChange.send()
    }

    private func depotAsset(matching url: URL, in package: ProjectPackage) -> DepotAsset? {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        return assets.first { asset in
            guard let stored = try? package.resolvedURL(for: asset) else { return false }
            return stored.standardizedFileURL.resolvingSymlinksInPath() == resolved
        }
    }

    private struct PendingStripperSplit {
        var sourceName: String
        var trackCount: Int
        var add: () -> Bool
        var discard: () -> Void
    }

    private enum CloseKind {
        case quit
        case closeWindow
        case switchProject
    }

    private var closePolicy: UnsavedClosePolicy {
        UnsavedClosePolicy(
            isDirty: isDirty,
            isRecording: fixerRecording,
            hasSavedProject: package != nil,
            projectName: projectName
        )
    }

    /// Save panel first, so cancelling it leaves a recording take running.
    /// Stop runs only after that, and only for Save or Don't Save.
    @discardableResult
    private func confirmClose(kind: CloseKind) -> Bool {
        if promptingClose { return false }
        promptingClose = true
        defer { promptingClose = false }
        guard confirmUnaddedStripperLeave() else { return false }
        let policy = closePolicy
        guard policy.shouldPrompt else { return true }
        let choice: UnsavedChoice = UITestMode.enabled ? .dontSave : UnsavedCloseAlert.ask(policy)
        let plan = UnsavedClose.decide(policy: policy, choice: choice)
        guard plan.proceed else { return false }
        if plan.needsSavePanel, presentNewPanel() == false { return false }
        if plan.stopRecording {
            fixer.stopTakeForClose()
        }
        if plan.writeChanges {
            do {
                try save()
            } catch {
                report(error)
                return false
            }
        } else if kind != .quit {
            discardUnsavedEdits()
        }
        return true
    }

    private func fileExists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    private func noteRecent(_ url: URL) {
        recentList.note(url: url)
        storeRecents()
    }

    private func persistRecents() {
        storeRecents()
    }

    private func storeRecents() {
        recentList = recentList.hidingMissing(fileExists: fileExists)
        if let recentDefaults {
            recentList.save(to: recentDefaults)
        }
        recentProjectURLs = recentList.urls
    }

    private func discardUnsavedEdits() {
        projectName = savedName
        projectNotes = savedProjectNotes
        selectedAssetID = savedSelection
        limiterSettings = savedLimiterSettings
        trimmerDocument = savedTrimmer
        guard let package else { return }
        package.manifest.projectName = savedName
        package.manifest.selectedAssetID = savedSelection
        package.manifest.projectNotes = savedProjectNotesField
        for index in package.manifest.assets.indices {
            let id = package.manifest.assets[index].id
            guard let saved = savedAssetNames[id] else { continue }
            let current = package.manifest.assets[index].displayName
            guard current != saved else { continue }
            package.manifest.assets[index].displayName = saved
            fixer.followDepotDisplayName(assetID: id, from: current, to: saved)
        }
        fixer.restore(data: savedFixerJSON) { id in
            guard let asset = package.manifest.assets.first(where: { $0.id == id }) else { return nil }
            guard package.health(of: asset) == .present else { return nil }
            return try? package.resolvedURL(for: asset)
        }
    }
}
